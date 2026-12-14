#!/bin/bash
# Run as root on the PRIMARY: shows weak password rejected + denied actions per limited role.
set -uo pipefail
B="/$PREFIX"; g() { aws ssm get-parameter --with-decryption --name "$B/db/$1" --query Parameter.Value --output text --region "${REGION:-us-east-1}"; }
echo "--- weak passwords must be rejected (validate_password, length>=16 + symbol)"
for pw in 'password123' 'Short1!' 'NoSymbolsInThisPassword1'; do
  mysql -e "CREATE USER 'weak'@'localhost' IDENTIFIED BY '$pw'" 2>&1 | head -1
done
echo "--- app_ro cannot write"; MYSQL_PWD=$(g app_ro_password) mysql -uapp_ro -h127.0.0.1 -e "INSERT INTO movienights.items(title) VALUES('x')" 2>&1 | head -1
echo "--- app_rw cannot drop or grant"; MYSQL_PWD=$(g app_rw_password) mysql -uapp_rw -h127.0.0.1 -e "DROP TABLE movienights.items" 2>&1 | head -1
MYSQL_PWD=$(g app_rw_password) mysql -uapp_rw -h127.0.0.1 -e "CREATE USER evil@'%' IDENTIFIED BY 'Xx-Evil-Password-123!'" 2>&1 | head -1
echo "--- admin only from localhost (never used by the app)"; mysql -e "SELECT user,host FROM mysql.user WHERE user IN ('admin','app_rw','app_ro','repl')"
