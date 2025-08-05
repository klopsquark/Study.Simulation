defmodule Simulation.StateCache do
  @moduledoc """
  ETS-based state cache for tile states to reduce GenServer calls and improve performance.
  
  This module provides:
  - Fast tile state access via ETS lookups
  - Cache invalidation on state changes
  - Dirty checking to avoid unnecessary updates
  - Batch operations for performance
  """
  
  use GenServer
  require Logger
  
  alias Simulation.Config.Simulation, as: SimConfig
  
  # ETS table name
  @table_name :simulation_state_cache
  
  # Cache statistics table
  @stats_table :simulation_cache_stats
  
  # PID cache for efficient message broadcasting
  @pid_cache :simulation_pid_cache
  
  # Client API
  
  @doc """
  Start the state cache GenServer.
  """
  def start_link(opts \\ []) do
    GenServer.start_link(__MODULE__, opts, name: __MODULE__)
  end
  
  @doc """
  Get the state of a single tile from cache.
  Returns {:ok, state} if cached, {:error, :not_cached} if not found.
  """
  def get_tile_state(tile_id) do
    case :ets.lookup(@table_name, tile_id) do
      [{^tile_id, state, _timestamp}] -> 
        increment_stat(:cache_hits)
        {:ok, state}
      [] -> 
        increment_stat(:cache_misses)
        {:error, :not_cached}
    end
  end
  
  @doc """
  Get all cached tile states as a map.
  """
  def get_all_states do
    states = :ets.tab2list(@table_name)
    |> Enum.map(fn {id, state, _timestamp} -> {id, state} end)
    |> Enum.into(%{})
    
    increment_stat(:bulk_reads)
    states
  end
  
  @doc """
  Update a single tile state in the cache.
  """
  def update_tile_state(tile_id, state) do
    GenServer.cast(__MODULE__, {:update_tile, tile_id, state})
  end
  
  @doc """
  Update multiple tile states in a batch operation.
  """
  def update_multiple_states(state_updates) when is_map(state_updates) do
    GenServer.cast(__MODULE__, {:update_multiple, state_updates})
  end
  
  @doc """
  Invalidate a specific tile's cache entry.
  """
  def invalidate_tile(tile_id) do
    GenServer.cast(__MODULE__, {:invalidate_tile, tile_id})
  end
  
  @doc """
  Clear all cache entries.
  """
  def clear_cache do
    GenServer.cast(__MODULE__, :clear_cache)
  end
  
  @doc """
  Get cache statistics.
  """
  def get_stats do
    case :ets.tab2list(@stats_table) do
      [] -> %{cache_hits: 0, cache_misses: 0, bulk_reads: 0, updates: 0}
      stats -> Enum.into(stats, %{})
    end
  end
  
  @doc """
  Check if a tile's state has changed (dirty checking).
  """
  def is_state_dirty?(tile_id, new_state) do
    case get_tile_state(tile_id) do
      {:ok, cached_state} ->
        # Compare relevant fields that affect UI
        dirty_fields_changed?(cached_state, new_state)
      {:error, :not_cached} ->
        true  # No cached state means it's "dirty"
    end
  end
  
  @doc """
  Get tiles that have changed since last update (for efficient LiveView updates).
  """
  def get_dirty_tiles(new_states) when is_map(new_states) do
    Enum.filter(new_states, fn {tile_id, state} ->
      is_state_dirty?(tile_id, state)
    end)
    |> Enum.into(%{})
  end
  
  @doc """
  Register a tile PID for efficient broadcasting.
  """
  def register_tile_pid(tile_id, pid) do
    GenServer.cast(__MODULE__, {:register_pid, tile_id, pid})
  end
  
  @doc """
  Get all registered tile PIDs for efficient broadcasting (replaces Registry.select).
  """
  def get_all_pids do
    case :ets.tab2list(@pid_cache) do
      [] -> []
      pids -> Enum.map(pids, fn {_tile_id, pid} -> pid end)
    end
  end
  
  @doc """
  Remove a tile PID from the cache.
  """
  def unregister_tile_pid(tile_id) do
    GenServer.cast(__MODULE__, {:unregister_pid, tile_id})
  end
  
  # GenServer callbacks
  
  @impl true
  def init(_opts) do
    # Create ETS tables
    :ets.new(@table_name, [:named_table, :public, :set, {:read_concurrency, true}])
    :ets.new(@stats_table, [:named_table, :public, :set, {:read_concurrency, true}])
    :ets.new(@pid_cache, [:named_table, :public, :set, {:read_concurrency, true}])
    
    # Initialize stats
    :ets.insert(@stats_table, {:cache_hits, 0})
    :ets.insert(@stats_table, {:cache_misses, 0})
    :ets.insert(@stats_table, {:bulk_reads, 0})
    :ets.insert(@stats_table, {:updates, 0})
    
    Logger.info("StateCache: ETS tables created (state, stats, pids)")
    
    {:ok, %{}}
  end
  
  @impl true
  def handle_cast({:update_tile, tile_id, state}, state_map) do
    timestamp = System.monotonic_time(:millisecond)
    :ets.insert(@table_name, {tile_id, state, timestamp})
    increment_stat(:updates)
    
    # Broadcast state change for subscribers
    pubsub_topic = SimConfig.get(:pubsub, :topic)
    Phoenix.PubSub.broadcast(Simulation.PubSub, "#{pubsub_topic}:cache", 
      {:tile_updated, tile_id, state})
    
    {:noreply, state_map}
  end
  
  @impl true
  def handle_cast({:update_multiple, state_updates}, state_map) do
    timestamp = System.monotonic_time(:millisecond)
    
    # Batch insert for better performance
    updates = Enum.map(state_updates, fn {tile_id, state} ->
      {tile_id, state, timestamp}
    end)
    
    :ets.insert(@table_name, updates)
    increment_stat(:updates, map_size(state_updates))
    
    # Broadcast batch update
    pubsub_topic = SimConfig.get(:pubsub, :topic)
    Phoenix.PubSub.broadcast(Simulation.PubSub, "#{pubsub_topic}:cache", 
      {:batch_updated, state_updates})
    
    Logger.debug("StateCache: Updated #{map_size(state_updates)} tiles in batch")
    
    {:noreply, state_map}
  end
  
  @impl true
  def handle_cast({:invalidate_tile, tile_id}, state_map) do
    :ets.delete(@table_name, tile_id)
    Logger.debug("StateCache: Invalidated tile #{inspect(tile_id)}")
    {:noreply, state_map}
  end
  
  @impl true
  def handle_cast(:clear_cache, state_map) do
    :ets.delete_all_objects(@table_name)
    Logger.info("StateCache: Cleared all cache entries")
    {:noreply, state_map}
  end
  
  @impl true
  def handle_cast({:register_pid, tile_id, pid}, state_map) do
    :ets.insert(@pid_cache, {tile_id, pid})
    Logger.debug("StateCache: Registered PID for tile #{inspect(tile_id)}")
    {:noreply, state_map}
  end
  
  @impl true
  def handle_cast({:unregister_pid, tile_id}, state_map) do
    :ets.delete(@pid_cache, tile_id)
    Logger.debug("StateCache: Unregistered PID for tile #{inspect(tile_id)}")
    {:noreply, state_map}
  end
  
  @impl true
  def handle_info(:periodic_cleanup, state_map) do
    # Clean up old entries (older than 5 minutes)
    cutoff_time = System.monotonic_time(:millisecond) - (5 * 60 * 1000)
    
    # Find and delete old entries
    old_entries = :ets.select(@table_name, [
      {{:"$1", :"$2", :"$3"}, [{:<, :"$3", cutoff_time}], [:"$1"]}
    ])
    
    Enum.each(old_entries, fn tile_id ->
      :ets.delete(@table_name, tile_id)
    end)
    
    if length(old_entries) > 0 do
      Logger.debug("StateCache: Cleaned up #{length(old_entries)} old entries")
    end
    
    # Schedule next cleanup
    Process.send_after(self(), :periodic_cleanup, 60_000)  # Every minute
    
    {:noreply, state_map}
  end
  
  # Private helper functions
  
  defp increment_stat(stat_name, count \\ 1) do
    :ets.update_counter(@stats_table, stat_name, count)
  end
  
  defp dirty_fields_changed?(old_state, new_state) do
    # Compare fields that affect the UI rendering
    ui_fields = [:type, :occupied_by, :direction, :internal_counter]
    
    Enum.any?(ui_fields, fn field ->
      Map.get(old_state, field) != Map.get(new_state, field)
    end)
  end
end