defmodule Wanda.Workflows.WorkflowExecution do
  @moduledoc """
  Schema for a persisted workflow execution.
  """

  use Ecto.Schema

  import Ecto.Changeset

  alias Wanda.Workflows.ActionInvocation

  @type t :: %__MODULE__{}

  @fields ~w(id status script arguments result)a
  @required_fields ~w(id status script)a

  @primary_key false
  schema "workflow_executions" do
    field :id, Ecto.UUID, primary_key: true
    field :status, :string
    field :script, :string
    field :arguments, {:array, :string}, default: []
    field :result, :map

    has_many :action_invocations, ActionInvocation, references: :id

    timestamps(type: :utc_datetime_usec)
  end

  @spec changeset(t() | Ecto.Changeset.t(), map()) :: Ecto.Changeset.t()
  def changeset(workflow_execution, params) do
    workflow_execution
    |> cast(params, @fields)
    |> validate_required(@required_fields)
    |> validate_inclusion(:status, ["pending", "running", "completed", "failed"])
  end
end
