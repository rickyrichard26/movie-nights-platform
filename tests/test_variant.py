"""Variant conformance: the platform code must carry the personal variant values (run in CI)."""

import re
import secrets
import string
from pathlib import Path

import yaml

from app.security import check_password

ROOT = Path(__file__).resolve().parent.parent


def tfvars() -> dict:
    out = {}
    for line in (ROOT / "terraform/terraform.tfvars").read_text().splitlines():
        m = re.match(r'^(\w+)\s*=\s*"?([^"#]+?)"?\s*(#.*)?$', line.strip())
        if m:
            out[m.group(1)] = m.group(2).strip()
    return out


def test_variant_values():
    v = tfvars()
    assert v["prefix"] == "ci-takahindangen-rick-2983"
    assert v["vpc_cidr"] == "10.15.0.0/16"
    assert (v["rpo_hours"], v["rto_minutes"], v["monthly_budget_usd"]) == ("4", "30", "15")
    assert v["db_engine"] == "mysql" and v["clickhouse_required"] == "false"
    assert v["cluster"] == "k3s-on-autoscaled-vms" and v["traffic_pattern"] == "scheduled-peaks"
    assert (v["alert_cpu_pct"], v["alert_5xx_per_min"], v["backup_retention_days"]) == ("60", "5", "30")


def test_hpa_target_matches_variant():
    docs = list(yaml.safe_load_all((ROOT / "k8s/30-hpa-pdb.yaml").read_text()))
    hpa = next(d for d in docs if d["kind"] == "HorizontalPodAutoscaler")
    assert (
        hpa["spec"]["metrics"][0]["resource"]["target"]["averageUtilization"] == int(tfvars()["hpa_cpu_target"]) == 70
    )
    assert hpa["spec"]["minReplicas"] >= 2


def test_deployment_hardening():
    dep = yaml.safe_load((ROOT / "k8s/10-deployment.yaml").read_text())
    spec = dep["spec"]["template"]["spec"]
    assert dep["spec"]["replicas"] >= 2
    assert spec["securityContext"]["runAsNonRoot"] is True
    assert spec["topologySpreadConstraints"][0]["topologyKey"] == "topology.kubernetes.io/zone"
    c = spec["containers"][0]
    assert c["livenessProbe"]["httpGet"]["path"] == "/healthz" and c["readinessProbe"]["httpGet"]["path"] == "/readyz"
    assert c["resources"]["requests"] and c["resources"]["limits"]


def test_generated_passwords_satisfy_variant_policy():
    """Terraform's random_password config must be at least as strict as the variant policy."""
    n = int(tfvars()["password_min_length"])
    assert n == 16
    tf = (ROOT / "terraform/modules/secrets/main.tf").read_text()
    assert "var.password_min_length + 8" in tf and "min_special      = 2" in tf
    alphabet = string.ascii_letters + string.digits + "!#%^*-_+="
    for _ in range(200):  # emulate the generator: length n+8, >=2 of each class
        pw = [secrets.choice(string.ascii_uppercase) for _ in range(2)] + [
            secrets.choice(string.ascii_lowercase) for _ in range(2)
        ]
        pw += [secrets.choice(string.digits) for _ in range(2)] + [secrets.choice("!#%^*-_+=") for _ in range(2)]
        pw += [secrets.choice(alphabet) for _ in range(n + 8 - len(pw))]
        assert check_password("".join(pw), n)["ok"]


def test_sql_policy_matches_variant():
    sql = (ROOT / "app/sql/mysql_roles.sql").read_text()
    assert "validate_password.length = 16" in sql and "special_char_count = 1" in sql
