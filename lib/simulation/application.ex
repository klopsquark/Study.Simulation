defmodule Simulation.Application do
  @moduledoc false

  use Application
  require Logger
  
  alias Simulation.Config.{Grid}
  alias Simulation.Config.Simulation, as: SimConfig

  @impl true
  def start(_type, _args) do
    children = [
      SimulationWeb.Telemetry,
      {DNSCluster, query: Application.get_env(:simulation, :dns_cluster_query) || :ignore},
      {Phoenix.PubSub, name: Simulation.PubSub},
      {Registry, keys: :unique, name: Simulation.Registry},
      {DynamicSupervisor, name: Simulation.TileSupervisor, strategy: :one_for_one},
      Simulation.StateCache,
      Simulation.MessageBatcher,
      Simulation.LoadMonitor,
      Simulation.Clock,
      SimulationWeb.Endpoint
    ]

    opts = [strategy: :one_for_one, name: Simulation.Supervisor]
    
    case Supervisor.start_link(children, opts) do
      {:ok, pid} ->
        # Create a sample grid after the application has started
        Task.start(fn ->
          Logger.info("Waiting for system to stabilize...")
          Process.sleep(1000)  # Give the system time to fully start
          Logger.info("Starting grid creation...")
          create_sample_grid()
          Logger.info("Grid creation task completed.")
        end)
        {:ok, pid}
      error ->
        Logger.error("Failed to start application: #{inspect(error)}")
        error
    end
  end

  @impl true
  def config_change(changed, _new, removed) do
    SimulationWeb.Endpoint.config_change(changed, removed)
    :ok
  end

  defp create_sample_grid do
    # Get the default layout from configuration
    case Grid.get_layout() do
      {:ok, layout_tiles} ->
        # Convert layout format to grid_config format
        grid_config = Enum.map(layout_tiles, fn tile ->
          base_config = Map.take(tile, [:direction, :delay])
          [id: {tile.x, tile.y}, type: tile.type, config: base_config]
        end)
        
        Logger.info("Creating #{length(grid_config)} tiles from '#{SimConfig.get(:grid, :default_layout)}' layout...")
        
        try do
          case Simulation.create_grid(grid_config) do
            :ok -> 
              Logger.info("Grid created successfully!")
              # Verify the grid was created
              Process.sleep(100)
              Simulation.debug_registry()
            error -> 
              Logger.error("Error creating grid: #{inspect(error)}")
          end
        rescue
          exception ->
            Logger.error("Exception during grid creation: #{inspect(exception)}")
            Logger.error("Stacktrace: #{inspect(__STACKTRACE__)}")
        end
        
      {:error, reason} ->
        Logger.error("Failed to get grid layout: #{reason}")
    end
  end
end

# Keep the old hardcoded layout as a comment for reference
# defp create_sample_grid_old do
#   # 10x10 grid with a winding path from source to sink
#   grid_config = [
#     # Source at top-left...
#     # (rest of the old grid configuration)