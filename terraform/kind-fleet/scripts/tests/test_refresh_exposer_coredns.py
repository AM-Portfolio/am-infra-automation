"""The CoreDNS refresh runs every 2 minutes, so a run with nothing new must change nothing.

Runs the Python that is embedded in refresh-exposer-coredns.sh against a pretend cluster:

    python -m pytest terraform/kind-fleet/scripts/tests
"""
import json
import re
import types
from pathlib import Path

import pytest

SCRIPT = Path(__file__).resolve().parents[1] / "refresh-exposer-coredns.sh"

STOCK = """.:53 {
    errors
    health {
       lameduck 5s
    }
    ready
    kubernetes cluster.local in-addr.arpa ip6.arpa {
       pods insecure
       fallthrough in-addr.arpa ip6.arpa
       ttl 30
    }
    prometheus :9153
    forward . /etc/resolv.conf {
       max_concurrent 1000
    }
    cache 30
    loop
    reload
    loadbalance
}
"""


def embedded_python() -> str:
    parts = re.findall(r"<<'PY'\n(.*?)\nPY\n", SCRIPT.read_text(encoding="utf-8"), re.DOTALL)
    return next(part for part in parts if "am-exposer-hosts" in part)


class Cluster:
    def __init__(self, corefile: str):
        self.corefile = corefile
        self.restarts = 0

    def run(self, cmd, **_kwargs):
        out = ""
        if "get" in cmd:
            out = json.dumps({"data": {"Corefile": self.corefile}})
        elif "patch" in cmd:
            patch = json.loads(Path(cmd[-1]).read_text(encoding="utf-8"))
            self.corefile = patch["data"]["Corefile"]
        elif "restart" in cmd:
            self.restarts += 1
        return types.SimpleNamespace(stdout=out, returncode=0)

    def refresh(self, monkeypatch, ip="172.18.0.9"):
        monkeypatch.setenv("HOSTS_LINE", f"{ip} redis.asrax.in kafka.asrax.in")
        monkeypatch.setenv("ENV_NAME", "prod")
        monkeypatch.setenv("EXPOSER_IP", ip)
        monkeypatch.setattr("subprocess.run", self.run)
        try:
            exec(compile(embedded_python(), str(SCRIPT), "exec"), {"__name__": "__main__"})
        except SystemExit as stop:
            assert not stop.code, "the script reported an error"


@pytest.mark.parametrize("drift", [4, 4000], ids=["fresh", "already-grown"])
def test_second_run_changes_nothing(monkeypatch, drift):
    cluster = Cluster(STOCK.replace("    forward", " " * drift + "forward"))
    cluster.refresh(monkeypatch)
    first = cluster.corefile
    assert cluster.restarts == 1

    for _ in range(3):
        cluster.refresh(monkeypatch)
    assert cluster.corefile == first
    assert cluster.restarts == 1
    assert "\n    forward . 8.8.8.8 8.8.4.4 {\n       max_concurrent 1000\n    }\n" in first
    assert len(first) < 1000, "the leftover spaces of earlier runs were kept"


def test_new_exposer_address_is_still_applied(monkeypatch):
    cluster = Cluster(STOCK)
    cluster.refresh(monkeypatch)
    cluster.refresh(monkeypatch, ip="172.18.0.77")
    assert cluster.restarts == 2
    assert "172.18.0.77 redis.asrax.in" in cluster.corefile
    assert "172.18.0.9 " not in cluster.corefile
    assert cluster.corefile.count("hosts {") == 1
