fn workflow(engine, host1) {

  let sbd_pacemaker = engine.gatherer.call(host1, "sbd_config@v1", "SBD_PACEMAKER");

  if sbd_pacemaker != "yes" {

    engine.operation.call(host1, "clustermaintenancechange@v1", #{ maintenance_mode: true });

    engine.retry.call(
      3,
      1000,
      engine.operation,
      [host1, "clusterstop@v1", %{}]
    );

    engine.sleep.call(5000);

    engine.operator.call("host1", "sbdconfig@v1", #{ SBD_PACEMAKER: "yes" });
    
    engine.retry.call(
      3,
      1000,
      engine.operation,
      [host1, "clusterstart@v1", %{}]
    );

    engine.sleep.call(5000);

    engine.operation.call(host1, "clustermaintenancechange@v1", #{ maintenance_mode: false });

    return "SBD_PACEMAKER parameter fixed";

  }
  
  return "nothing to do";

}