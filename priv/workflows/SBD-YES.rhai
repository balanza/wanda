fn workflow(engine, host1) {

  let sbd_pacemaker = engine.gatherer.call(host1, "sbd_config@v1", "SBD_PACEMAKER");

  if sbd_pacemaker != "yes" {

    engine.sleep.call(3000);

    engine.operator.call("host1", "sbdconfig@v1", #{ SBD_PACEMAKER: "yes" });

    return "SBD_PACEMAKER parameter fixed";

  }
  
  return "nothing to do";

}