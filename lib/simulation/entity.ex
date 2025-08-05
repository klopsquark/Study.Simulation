defmodule Simulation.Entity do
  @moduledoc """
  Represents an entity moving through the simulation grid.
  """
  
  alias Simulation.Config.Simulation, as: SimConfig

  defstruct id: nil, created_at: nil

  @doc """
  Creates a new entity with a unique ID and timestamp.
  """
  def new(step_count) do
    %__MODULE__{
      id: generate_id(),
      created_at: step_count
    }
  end

  defp generate_id do
    id_length = SimConfig.get(:entity, :id_length) || 8
    :crypto.strong_rand_bytes(id_length) 
    |> Base.encode64() 
    |> binary_part(0, id_length)
  end
end