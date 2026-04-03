fn workflow(engine, host_id) {
  let saptune_status = engine.gatherer.call(host_id, "saptune@v1", "status");

  if saptune_status.result.notes_enabled != saptune_status.result.notes_applied {
     return "notes are different";
  } 

  return "notes are the same";

}