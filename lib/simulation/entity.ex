defmodule Simulation.Entity do
  @moduledoc """
  Represents an entity moving through the simulation.
  """
  defstruct id: nil, spawned_at: nil

  def new(step_count) do
    %__MODULE__{
      id: :crypto.strong_rand_bytes(16) |> Base.encode16(case: :lower),
      spawned_at: step_count
    }
  end
end
