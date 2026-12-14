# ---- MySQL 8.0 primary / replica bootstrap (vars exported by Terraform: DB_ROLE PEER_IP DATA_VOLUME_ID ...) ----
base_setup
SSM_BASE="/$PREFIX"

# 1) data lives on its own encrypted EBS volume mounted at /var/lib/mysql (separate from the OS disk)
DEV="/dev/disk/by-id/nvme-Amazon_Elastic_Block_Store_${DATA_VOLUME_ID//-/}"
for _ in $(seq 1 60); do [ -e "$DEV" ] && break; sleep 5; done
[ -e "$DEV" ] || { echo "data disk $DEV did not appear"; exit 1; }
blkid "$DEV" >/dev/null 2>&1 || mkfs.ext4 -m 0 -L mysqldata "$DEV"
mkdir -p /var/lib/mysql
grep -q 'LABEL=mysqldata' /etc/fstab || echo 'LABEL=mysqldata /var/lib/mysql ext4 defaults,nofail 0 2' >>/etc/fstab
mount /var/lib/mysql
rmdir /var/lib/mysql/lost+found 2>/dev/null || true

# 2) install + configure (GTID async binlog replication)
retry 5 apt-get install -y mysql-server
systemctl stop mysql
SID=1; [ "$DB_ROLE" = "replica" ] && SID=2
# Keep a single listener directive, independent of Ubuntu include order.
DB_IP=$(ip -4 route get 169.254.169.254 | awk '{for(i=1;i<NF;i++) if($i=="src"){print $(i+1); exit}}')
[[ "$DB_IP" == 10.15.20.10 || "$DB_IP" == 10.15.21.10 ]] || exit 1
sed -Ei '/^[[:space:]]*bind[-_]address[[:space:]]*=/d' /etc/mysql/mysql.conf.d/mysqld.cnf
cat >/etc/mysql/mysql.conf.d/99-movienights.cnf <<CNF
[mysqld]
bind-address = 127.0.0.1,$DB_IP
mysqlx = OFF
skip_name_resolve = ON
server-id = $SID
log_bin = /var/lib/mysql/binlog
binlog_format = ROW
binlog_expire_logs_seconds = 259200
gtid_mode = ON
enforce_gtid_consistency = ON
log_replica_updates = ON
relay_log = relay-bin
innodb_buffer_pool_size = 384M
max_connections = 100
local_infile = OFF
CNF
if [ "$DB_ROLE" = "replica" ]; then
  printf 'read_only = ON\nsuper_read_only = ON\n' >>/etc/mysql/mysql.conf.d/99-movienights.cnf
fi
mysqld --validate-config --user=mysql || exit 1
systemctl start mysql
for _ in $(seq 1 30); do mysqladmin ping --silent && break; sleep 2; done

ADMIN_PW=$(ssm_get "$SSM_BASE/db/admin_password")
# Both primary and replica need the maintenance password; replica bootstrap runs with set -u.
SQL() { mysql --force -e "$1"; }

if [ "$DB_ROLE" = "primary" ]; then
  RW=$(ssm_get "$SSM_BASE/db/app_rw_password")
  RO=$(ssm_get "$SSM_BASE/db/app_ro_password")
  REPL=$(ssm_get "$SSM_BASE/db/repl_password")
  umask 077
  sed -e "s|__ADMIN_PW__|$ADMIN_PW|g" -e "s|__RW_PW__|$RW|g" -e "s|__RO_PW__|$RO|g" -e "s|__REPL_PW__|$REPL|g" \
    -e "s|validate_password.length = 16|validate_password.length = $PW_MIN_LENGTH|" /tmp/roles.sql.tpl >/tmp/roles.sql
  mysql --force </tmp/roles.sql || true
  shred -u /tmp/roles.sql /tmp/roles.sql.tpl
  [ "$(mysql -N -e "SELECT COUNT(*) FROM mysql.user WHERE user='app_rw'")" -ge 1 ] || { echo "role setup failed"; exit 1; }
else
  # replica: same password policy locally (so it can be promoted), then follow the primary
  mysql -e "SET sql_log_bin=0; INSTALL COMPONENT 'file://component_validate_password'; SET PERSIST validate_password.length=$PW_MIN_LENGTH; SET PERSIST validate_password.policy='MEDIUM';" || true
  REPL=$(ssm_get "$SSM_BASE/db/repl_password")
  until MYSQL_PWD="$REPL" mysql -h "$PEER_IP" -urepl -e 'SELECT 1' >/dev/null 2>&1; do echo "waiting for primary $PEER_IP"; sleep 15; done
  mysql -e "STOP REPLICA; CHANGE REPLICATION SOURCE TO SOURCE_HOST='$PEER_IP', SOURCE_USER='repl', SOURCE_PASSWORD='$REPL', SOURCE_AUTO_POSITION=1, GET_SOURCE_PUBLIC_KEY=1; START REPLICA;"
fi

# 3) credentials file for the non-root maintenance jobs (backup, metrics): admin over the unix socket
install -m 0640 -o root -g mysql /dev/null /etc/mysql/admin.cnf
printf '[client]\nuser=admin\npassword=%s\nsocket=/var/run/mysqld/mysqld.sock\n' "$ADMIN_PW" >/etc/mysql/admin.cnf
if [ "$DB_ROLE" = "replica" ]; then # admin arrives through replication; wait for it
  for _ in $(seq 1 40); do mysql --defaults-extra-file=/etc/mysql/admin.cnf -e 'SELECT 1' >/dev/null 2>&1 && break; sleep 5; done
fi

# 4) logical backups every BACKUP_EVERY_HOURS h (= RPO/2) to S3, run as the unprivileged mysql user
chmod 0755 /usr/local/bin/mysql-backup.sh
cat >/etc/systemd/system/mysql-backup.service <<UNIT
[Unit]
Description=Logical backup of movienights to S3
[Service]
Type=oneshot
User=mysql
Environment=HOME=/tmp AWS_DEFAULT_REGION=$REGION BACKUP_BUCKET=$BACKUP_BUCKET
ExecStart=/usr/local/bin/mysql-backup.sh
UNIT
cat >/etc/systemd/system/mysql-backup.timer <<UNIT
[Unit]
Description=mysql backup every ${BACKUP_EVERY_HOURS}h
[Timer]
OnCalendar=*-*-* 0/${BACKUP_EVERY_HOURS}:15:00
Persistent=true
[Install]
WantedBy=timers.target
UNIT

# 5) metrics: replication lag + connections every minute (custom CloudWatch metrics)
cat >/usr/local/bin/mysql-metrics.sh <<'M'
#!/bin/bash
set -uo pipefail
Q="mysql --defaults-extra-file=/etc/mysql/admin.cnf -N"
CONN=$($Q -e "SHOW GLOBAL STATUS LIKE 'Threads_connected'" | awk '{print $2}')
LAG=$($Q -e "SHOW REPLICA STATUS\G" 2>/dev/null | awk '/Seconds_Behind_Source/ {print $2}')
args=(--namespace "$PREFIX/MySQL" --region "$REGION" --metric-data "MetricName=ThreadsConnected,Value=${CONN:-0},Unit=Count")
[ -n "${LAG:-}" ] && { [ "$LAG" = "NULL" ] && LAG=9999; args+=("MetricName=ReplicationLagSeconds,Value=$LAG,Unit=Seconds"); }
aws cloudwatch put-metric-data "${args[@]}"
M
chmod 0755 /usr/local/bin/mysql-metrics.sh
cat >/etc/systemd/system/mysql-metrics.service <<UNIT
[Unit]
Description=Publish MySQL metrics
[Service]
Type=oneshot
User=mysql
Environment=HOME=/tmp PREFIX=$PREFIX REGION=$REGION
ExecStart=/usr/local/bin/mysql-metrics.sh
UNIT
cat >/etc/systemd/system/mysql-metrics.timer <<'UNIT'
[Unit]
Description=mysql metrics every minute
[Timer]
OnCalendar=minutely
[Install]
WantedBy=timers.target
UNIT

# 6) CloudWatch agent: DB error log + bootstrap log -> CloudWatch Logs, disk/mem metrics
retry 5 curl -fsSL https://amazoncloudwatch-agent.s3.amazonaws.com/ubuntu/amd64/latest/amazon-cloudwatch-agent.deb -o /tmp/cwa.deb
dpkg -i /tmp/cwa.deb && rm -f /tmp/cwa.deb
cat >/opt/aws/amazon-cloudwatch-agent/etc/amazon-cloudwatch-agent.json <<CW
{"agent":{"run_as_user":"root"},
 "metrics":{"append_dimensions":{"InstanceId":"\${aws:InstanceId}"},
   "metrics_collected":{"disk":{"measurement":["used_percent"],"resources":["/var/lib/mysql"],"metrics_collection_interval":60},
                         "mem":{"measurement":["mem_used_percent"],"metrics_collection_interval":60}}},
 "logs":{"logs_collected":{"files":{"collect_list":[
   {"file_path":"/var/log/mysql/error.log","log_group_name":"/$PREFIX/mysql","log_stream_name":"{instance_id}-error"},
   {"file_path":"/var/log/bootstrap.log","log_group_name":"/$PREFIX/bootstrap","log_stream_name":"{instance_id}-$DB_ROLE"}]}}}}
CW
systemctl enable --now amazon-cloudwatch-agent
systemctl daemon-reload
systemctl enable --now mysql-backup.timer mysql-metrics.timer
echo "db bootstrap ($DB_ROLE) finished"
