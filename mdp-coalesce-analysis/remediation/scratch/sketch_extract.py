@dg.multi_asset(specs=RUNNABLE_SPECS, can_subset=True, name="coalesce_nodes")
def coalesce_nodes(context: dg.AssetExecutionContext, coalesce: CoalesceResource):
    # NODE_FOR_KEY maps an asset key to its Coalesce (location, name) pair.
    nodes = [NODE_FOR_KEY[key] for key in sorted(context.selected_asset_keys)]
    selector = " OR ".join(f"{{ location: {location} name: {name} }}" for location, name in nodes)
    run_counter = coalesce.post("/scheduler/startRun", json={
        "runDetails": {"environmentID": coalesce.environment_id, "includeNodesSelector": selector},
        "userCredentials": coalesce.snowflake_key_pair_credentials(),
        # "parameters": {...}  # complete set only; environment defaults are not merged in
    })["runCounter"]
    status = coalesce.poll("/scheduler/runStatus", params={"runCounter": run_counter})  # until a terminal runStatus
    if status["runStatus"] not in coalesce.success_statuses or status.get("hasTestFailures"):
        raise dg.Failure(f"Coalesce run {run_counter} ended as {status['runStatus']}", metadata={"run_link": status.get("runLink")})
    for key in context.selected_asset_keys:
        yield dg.MaterializeResult(asset_key=key, metadata={"coalesce_run": run_counter})
