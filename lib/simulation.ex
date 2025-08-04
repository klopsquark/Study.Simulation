defmodule Simulation do
  @moduledoc """
  Simulation keeps the contexts that define your domain
  and business logic.

  Contexts are also responsible for managing your data, regardless
  if it comes from the database, an external API or others.
  """

  def create_grid(grid_config) when is_list(grid_config) do
    for tile_opts <- grid_config do
      DynamicSupervisor.start_child(Simulation.TileSupervisor, {Simulation.TileServer, tile_opts})
    end
    :ok
  end

  def get_grid_state() do
    Registry.select(Simulation.Registry, [{{:_, :_}, [], [:"$_"]}])
    |> Enum.map(&GenServer.call(&1, :get_state))
  end
end
