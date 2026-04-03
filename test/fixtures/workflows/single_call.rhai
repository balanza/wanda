fn workflow(engine, host_id) {
  let result = engine.gatherer.call(host_id, "foo@v1", "arg");
  result
}
