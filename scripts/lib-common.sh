# ---- common bootstrap library (prepended to every VM role script by Terraform) ----
# Hardening: no SSH keys / no sshd (SSM Session Manager only), unattended security updates,
# IMDSv2 everywhere, no secret ever appears in user data (only SSM parameter NAMES).
set -euo pipefail
exec > >(tee -a /var/log/bootstrap.log) 2>&1
export DEBIAN_FRONTEND=noninteractive HOME=/root

imds() {
  local t
  t=$(curl -sS -X PUT http://169.254.169.254/latest/api/token -H 'X-aws-ec2-metadata-token-ttl-seconds: 120')
  curl -sS -H "X-aws-ec2-metadata-token: $t" "http://169.254.169.254/latest/meta-data/$1"
}
retry() { # retry <attempts> <cmd...>
  local n=$1 i=0; shift
  until "$@"; do i=$((i + 1)); [ "$i" -ge "$n" ] && return 1; sleep 10; done
}

base_setup() {
  retry 30 apt-get update -y
  retry 5 apt-get install -y curl unzip jq unattended-upgrades ca-certificates
  printf 'APT::Periodic::Update-Package-Lists "1";\nAPT::Periodic::Unattended-Upgrade "1";\n' >/etc/apt/apt.conf.d/20auto-upgrades
  systemctl disable --now ssh ssh.socket 2>/dev/null || true # no SSH at all
  if ! command -v aws >/dev/null; then
    retry 5 curl -fsSL https://awscli.amazonaws.com/awscli-exe-linux-x86_64.zip -o /tmp/awscli.zip
    unzip -q /tmp/awscli.zip -d /tmp && /tmp/aws/install && rm -rf /tmp/aws /tmp/awscli.zip
  fi
  export AWS_DEFAULT_REGION="$REGION"
  hostnamectl set-hostname "$PREFIX-$(imds instance-id)"
}

ssm_get() { # ssm_get <full parameter name>
  retry 40 aws ssm get-parameter --with-decryption --name "$1" --query Parameter.Value --output text --region "$REGION"
}

write_secret() { # write_secret <path> <value> <owner>  -> mode 0400, readable only by the service user
  install -m 0400 -o "$3" -g "$3" /dev/null "$1"
  printf '%s' "$2" >"$1"
}
