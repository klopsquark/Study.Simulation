defmodule Simulation do
  @moduledoc """
  Main simulation module that provides functions to create and manage the grid.
  """
  require Logger
  
  alias Simulation.{TileServer, Entity, StateCache}
  alias Simulation.Config.Simulation, as: SimConfig

  @doc """
  Creates a grid of tiles based on the provided configuration.
  """
  def create_grid(grid_config) do
    Logger.info("Starting grid creation with #{length(grid_config)} tiles")
    
    results = Enum.map(grid_config, fn tile_config ->
      id = tile_config[:id]
      Logger.debug("Creating tile at #{inspect(id)}")
      
      try do
        # Use the fully qualified module name
        case DynamicSupervisor.start_child(Simulation.TileSupervisor, {Simulation.TileServer, tile_config}) do
          {:ok, pid} -> 
            Logger.debug("  ✓ Tile #{inspect(id)} started with PID: #{inspect(pid)}")
            # Verify it's registered
            Process.sleep(10)
            registry_name = SimConfig.get(:registry, :name)
            case Registry.lookup(registry_name, id) do
              [{reg_pid, _}] -> 
                Logger.debug("    ✓ Registered in Registry as #{inspect(reg_pid)}")
              [] -> 
                Logger.warn("    ✗ NOT registered in Registry!")
            end
            :ok
            
          {:error, {:already_started, pid}} ->
            Logger.debug("  - Tile #{inspect(id)} already exists with PID: #{inspect(pid)}")
            :ok
            
          {:error, reason} -> 
            Logger.error("  ✗ Failed to start tile #{inspect(id)}: #{inspect(reason)}")
            {:error, reason}
        end
      rescue
        exception ->
          Logger.error("  ✗ Exception creating tile #{inspect(id)}: #{inspect(exception)}")
          Logger.error("  Stack: #{inspect(__STACKTRACE__)}")
          {:error, exception}
      end
    end)
    
    errors = Enum.filter(results, &match?({:error, _}, &1))
    
    if length(errors) > 0 do
      Logger.error("Grid creation completed with #{length(errors)} errors: #{inspect(errors)}")
    else
      Logger.info("✓ All #{length(grid_config)} tiles created successfully")
    end
    
    :ok
  end

  @doc """
  Returns the current state of all tiles in the grid using cache when possible.
  Falls back to direct GenServer calls if cache is empty.
  """
  def get_grid_state_alt do
    # Try to get from cache first
    cached_states = StateCache.get_all_states()
    
    if map_size(cached_states) > 0 do
      Logger.debug("get_grid_state_alt: Using cached states (#{map_size(cached_states)} tiles)")
      cached_states
    else
      # Fallback to direct GenServer calls and populate cache
      Logger.debug("get_grid_state_alt: Cache empty, fetching from GenServers")
      get_grid_state_direct()
    end
  end
  
  @doc """
  Direct GenServer-based grid state retrieval (bypasses cache).
  Used as fallback and for cache population.
  """
  def get_grid_state_direct do
    try do
      children = DynamicSupervisor.which_children(Simulation.TileSupervisor)
      Logger.debug("get_grid_state_direct: Found #{length(children)} supervisor children")
      
      if length(children) == 0 do
        Logger.debug("get_grid_state_direct: No children in supervisor")
        %{}
      else
        # Get states from all running tile processes
        states = children
        |> Enum.map(fn {_, pid, _, _} ->
          case GenServer.call(pid, :get_state, 1000) do
            state -> 
              {state.id, state}
          end
        end)
        |> Enum.into(%{})
        
        # Populate the cache with fresh data
        StateCache.update_multiple_states(states)
        Logger.debug("get_grid_state_direct: Populated cache with #{map_size(states)} states")
        
        states
      end
    rescue
      error -> 
        Logger.error("Error in get_grid_state_direct: #{inspect(error)}")
        %{}
    end
  end
  
  @doc """
  Get only tiles that have changed since last UI update (for efficient LiveView updates).
  """
  def get_dirty_tiles do
    # Get current states
    current_states = get_grid_state_direct()
    
    # Find dirty tiles
    dirty_tiles = StateCache.get_dirty_tiles(current_states)
    
    Logger.debug("get_dirty_tiles: Found #{map_size(dirty_tiles)} dirty tiles out of #{map_size(current_states)} total")
    dirty_tiles
  end

  @doc """
  Alternative grid state function using Registry keys
  """
  def get_grid_state do
    try do
      # Get all keys from the registry
      registry_name = SimConfig.get(:registry, :name)
      keys = Registry.keys(registry_name, self())
      Logger.debug("Registry keys for current process: #{inspect(keys)}")
      
      # Try a different approach - get all registered names
      all_entries = for {key, pid} <- Registry.lookup(registry_name, {0, 0}) do
        case GenServer.call(pid, :get_state, 1000) do
          state -> {state.id, state}
        end
      end
      
      Enum.into(all_entries, %{})
    rescue
      error ->
        Logger.error("Error in get_grid_state: #{inspect(error)}")
        %{}
    end
  end

  @doc """
  Debug function to check what's in the registry using a simpler approach
  """
  def debug_registry do
    try do
      Logger.info("=== REGISTRY DEBUG ===")
      
      # Check DynamicSupervisor children
      children = DynamicSupervisor.which_children(Simulation.TileSupervisor)
      Logger.info("DynamicSupervisor children: #{length(children)}")
      
      # Try to get state from each child
      states = Enum.map(children, fn {_, pid, _, _} ->
        try do
          state = GenServer.call(pid, :get_state, 1000)
          Logger.info("  #{inspect(state.id)} -> #{inspect(pid)} (type: #{state.type})")
          {state.id, pid}
        rescue
          error ->
            Logger.error("  Error getting state from #{inspect(pid)}: #{inspect(error)}")
            nil
        end
      end)
      |> Enum.filter(&(&1 != nil))
      
      Logger.info("Successfully got #{length(states)} tile states")
      Logger.info("======================")
      
      Enum.into(states, %{})
    rescue
      error ->
        Logger.error("Error in debug_registry: #{inspect(error)}")
        %{}
    end
  end

  @doc """
  Create a simple test grid for debugging
  """
  def create_test_grid do
    simple_config = [
      [id: {0, 0}, type: :source, config: %{direction: :south, spawn_interval: SimConfig.get(:entity, :spawn_interval)}],
      [id: {1, 0}, type: :conveyor, config: %{direction: :south}],
      [id: {2, 0}, type: :sink, config: %{}]
    ]
    
    create_grid(simple_config)
  end
end