#!/usr/bin/env python3
"""Minimal Flink SQL client for Confluent Cloud (REST API, no CLI login needed).

Usage:
  flink.py run <file.sql> [--name NAME] [--prop k=v ...] [--wait] [--results N] [--timeout S]
  flink.py status <name>
  flink.py results <name> [--max N]
  flink.py stop <name>
  flink.py delete <name>

Environment: ORG_ID ENV_ID ENV_NAME CLUSTER_NAME POOL_ID SA_ID FLINK_URL FLINK_KEY FLINK_SECRET
(load them with `. scripts/env.sh`). ${VAR} placeholders in the SQL are replaced from the environment.
"""
import argparse, base64, json, os, re, sys, time, urllib.request, urllib.error, uuid

E = os.environ
BASE = f"{E['FLINK_URL']}/sql/v1/organizations/{E['ORG_ID']}/environments/{E['ENV_ID']}"
AUTH = "Basic " + base64.b64encode(f"{E['FLINK_KEY']}:{E['FLINK_SECRET']}".encode()).decode()


def call(method, path, body=None):
    req = urllib.request.Request(BASE + path, method=method, headers={"Authorization": AUTH, "Content-Type": "application/json"})
    data = json.dumps(body).encode() if body is not None else None
    try:
        with urllib.request.urlopen(req, data) as r:
            txt = r.read()
            return json.loads(txt) if txt else {}
    except urllib.error.HTTPError as e:
        sys.exit(f"HTTP {e.code} {method} {path}: {e.read().decode()[:600]}")


def status(name):
    return call("GET", f"/statements/{name}")


def results(name, max_rows=20, quiet=False):
    rows, path, empty = [], f"/statements/{name}/results", 0
    while path and len(rows) < max_rows and empty < 40:
        r = call("GET", path)
        data = r.get("results", {}).get("data", [])
        rows.extend(data)
        nxt = r.get("metadata", {}).get("next")
        path = nxt.split(BASE, 1)[1] if nxt else None
        if not data and path:
            empty += 1
            time.sleep(2)
    for row in rows[:max_rows]:
        print(json.dumps(row.get("row")) if not quiet else row.get("row"))
    return rows


def run(args):
    sql = open(args.file).read()
    sql = re.sub(r"\$\{(\w+)\}", lambda m: E[m.group(1)], sql)
    name = args.name or ("s-" + uuid.uuid4().hex[:12])
    props = {"sql.current-catalog": E["ENV_NAME"], "sql.current-database": E["CLUSTER_NAME"]}
    for p in args.prop or []:
        k, v = p.split("=", 1)
        props[k] = v
    body = {"name": name, "organization_id": E["ORG_ID"], "environment_id": E["ENV_ID"],
            "spec": {"statement": sql, "properties": props, "compute_pool_id": E["POOL_ID"], "principal": E["SA_ID"]}}
    call("POST", "/statements", body)
    print(f"statement {name} submitted")
    if not (args.wait or args.results):
        return
    deadline = time.time() + args.timeout
    while time.time() < deadline:
        st = status(name)["status"]
        phase = st["phase"]
        if phase in ("COMPLETED", "FAILED", "STOPPED"):
            break
        if phase == "RUNNING" and not args.results and not args.until_complete:
            break
        if phase == "RUNNING" and args.results:
            break
        time.sleep(3)
    print(f"phase: {phase}" + (f" - {st.get('detail','')}" if phase == "FAILED" else ""))
    if phase == "FAILED":
        sys.exit(1)
    if args.results:
        results(name, args.results)


def main():
    ap = argparse.ArgumentParser()
    sub = ap.add_subparsers(dest="cmd", required=True)
    r = sub.add_parser("run"); r.add_argument("file"); r.add_argument("--name"); r.add_argument("--prop", action="append")
    r.add_argument("--wait", action="store_true"); r.add_argument("--until-complete", action="store_true")
    r.add_argument("--results", type=int, default=0); r.add_argument("--timeout", type=int, default=300)
    for c in ("status", "stop", "delete", "results"):
        p = sub.add_parser(c); p.add_argument("name")
        if c == "results": p.add_argument("--max", type=int, default=20)
    a = ap.parse_args()
    if a.cmd == "run": run(a)
    elif a.cmd == "status":
        st = status(a.name)["status"]; print(st["phase"], st.get("detail", ""))
    elif a.cmd == "results": results(a.name, a.max)
    elif a.cmd == "stop":
        s = status(a.name); s["spec"]["stopped"] = True
        call("PUT", f"/statements/{a.name}", s); print("stopping")
    elif a.cmd == "delete":
        call("DELETE", f"/statements/{a.name}"); print("deleted")


if __name__ == "__main__":
    main()
