#!/bin/bash
# Run via SSM on the existing CSS4005 primary only. No credential input.
set -euo pipefail
umask 077
cd /etc/mysql/mysql.conf.d
ip -4 -o addr show | grep -q 'inet 10\.15\.20\.10/'
test "$(mysql -NBe 'SELECT @@server_id,@@read_only')" = $'1\t0'
target=127.0.0.1,10.15.20.10
current=$(mysql -NBe 'SELECT @@bind_address')
if [[ "$current" == "$target" ]]; then echo 'Already configured'; exit 0; fi
test "$current" = 127.0.0.1
test -f mysqld.cnf
test -f 99-movienights.cnf
backup=$(mktemp -d /root/movie-nights-mysql.XXXXXXXX)
cp -p mysqld.cnf 99-movienights.cnf "$backup/"
echo "Backup: $backup"
restarted=no
rollback() {
  trap - ERR
  echo "Restoring previous MySQL configuration" >&2
  cp -p "$backup"/{mysqld.cnf,99-movienights.cnf} .
  if [[ "$restarted" == yes ]]; then systemctl restart mysql; fi
  exit 1
}
trap rollback ERR
sed -Ei '/^[[:space:]]*bind[-_]address[[:space:]]*=/d' mysqld.cnf
sed -Ei "s/^[[:space:]]*bind[-_]address[[:space:]]*=.*/bind-address = $target/" 99-movienights.cnf
grep -Fxq "bind-address = $target" 99-movienights.cnf
mysqld --validate-config --user=mysql
restarted=yes
systemctl restart mysql
test "$(mysql -NBe 'SELECT @@bind_address')" = "$target"
trap - ERR
mysql -e 'SELECT @@bind_address, @@server_id, @@read_only, @@gtid_mode'
