///|
pub fn program() -> @moui.Program[@model.Model, @model.Msg] {
  @moui.Program::simple_with_environment(
    init=@model.Model::new(),
    update=(model, msg) => @model.update(model, msg),
    view=(model, environment) => @ui.view(model, environment),
  )
}
