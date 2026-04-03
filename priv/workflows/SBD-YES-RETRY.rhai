fn workflow(engine, host1) {

  let sbd_pacemaker = engine.retry.call(
    3,
    5000,
    engine.gatherer,
    [host1, "sbd_config@v1", "SBD_PACEMAKER"]
  );

  if sbd_pacemaker != "yes" {

    engine.sleep.call(3000);

    engine.retry.call(
      3,
      5000,
      engine.operator,
      [host1, "sbdconfig@v1", #{ SBD_PACEMAKER: "yes" }]
    );

    return "SBD_PACEMAKER parameter fixed";

  }
  
  return "nothing to do";

}