# Loads the example with a stub Snowflake connection. Proves the factory wiring only; no SQL reaches Snowflake.
import sys, inspect, importlib.util
from contextlib import contextmanager
import dagster as dg
from dagster_snowflake import SnowflakeResource
spec = importlib.util.spec_from_file_location("ex", sys.argv[1]); ex = importlib.util.module_from_spec(spec); spec.loader.exec_module(ex)
COUNT = {"n": 0}; SEEN = []
class Cur:
    def execute(self, sql): SEEN.append(sql); return self
    def fetchone(self): return (COUNT["n"],)
    def close(self): pass
class Conn:
    def cursor(self): return Cur()
class Fake(SnowflakeResource):
    @contextmanager
    def get_connection(self, raw_conn=True):
        yield Conn()
print("dagster", dg.__version__, "python", sys.version.split()[0])
print("asset_check params:", [p for p in inspect.signature(dg.asset_check).parameters])
rows = ex.load_manifest(); defs = ex.build_definitions(Fake(account="x", user="y", password="z"), rows)
dg.Definitions.validate_loadable(defs)
g = defs.resolve_asset_graph()
print("rows", len(rows), "check keys", len(g.asset_check_keys), "asset keys", len(g.get_all_asset_keys()))
blocking = sum(1 for cd in defs.asset_checks for s in cd.check_specs if s.blocking)
print("blocking", blocking, "non-blocking", len(g.asset_check_keys) - blocking)
job = defs.resolve_job_def("mdp_heavy_checks")
for n in (0, 7):
    COUNT["n"] = n; SEEN.clear(); r = job.execute_in_process(raise_on_error=False)
    ev = r.get_asset_check_evaluations()
    print("stub count", n, "-> run success", r.success, "evaluations", len(ev), "passed", sum(1 for e in ev if e.passed), "failed", sum(1 for e in ev if not e.passed), "sql statements sent to stub", len(SEEN))
sch = defs.resolve_schedule_def("mdp_heavy_checks_schedule"); print("schedule", sch.cron_schedule, sch.execution_timezone)
