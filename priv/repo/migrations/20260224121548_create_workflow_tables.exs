defmodule Wanda.Repo.Migrations.CreateWorkflowTables do
  use Ecto.Migration

  def change do
    create table(:workflow_executions, primary_key: false) do
      add :id, :uuid, primary_key: true
      add :status, :string, null: false
      add :script, :text, null: false
      add :arguments, :jsonb, null: false, default: "[]"
      add :result, :jsonb

      timestamps(type: :utc_datetime_usec)
    end

    create table(:action_invocations) do
      add :workflow_execution_id,
          references(:workflow_executions, type: :uuid, on_delete: :delete_all),
          null: false

      add :action_index, :integer, null: false
      add :action_type, :string, null: false
      add :args, :jsonb, null: false, default: "[]"
      add :result, :jsonb

      timestamps(type: :utc_datetime_usec)
    end

    create unique_index(:action_invocations, [:workflow_execution_id, :action_index])
    create index(:action_invocations, [:workflow_execution_id])
  end
end
