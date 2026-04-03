defmodule Wanda.Workflows.ActionInvocation do
  @moduledoc """
  Schema for a persisted action invocation within a workflow execution.
  """

  use Ecto.Schema

  import Ecto.Changeset

  alias Wanda.Workflows.WorkflowExecution

  @type t :: %__MODULE__{}

  @fields ~w(workflow_execution_id action_index action_type args result)a
  @required_fields ~w(workflow_execution_id action_index action_type args)a

  schema "action_invocations" do
    belongs_to :workflow_execution, WorkflowExecution, type: :binary_id
    field :action_index, :integer
    field :action_type, :string
    field :args, {:array, :string}
    field :result, :map

    timestamps(type: :utc_datetime_usec)
  end

  @spec changeset(t() | Ecto.Changeset.t(), map()) :: Ecto.Changeset.t()
  def changeset(action_invocation, params) do
    action_invocation
    |> cast(params, @fields)
    |> validate_required(@required_fields)
    |> unique_constraint([:workflow_execution_id, :action_index])
  end
end
