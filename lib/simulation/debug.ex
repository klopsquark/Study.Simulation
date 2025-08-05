defmodule Simulation.Debug do
  @moduledoc """
  Debug utilities for development and troubleshooting of the simulation.
  Provides tools for inspecting state, testing components, and debugging issues.
  """
  
  require Logger
  alias Simulation.{Entity, TileServer}
  alias Simulation.Config.Simulation, as: SimConfig

  @doc """
  Generates a test entity with optional step count.
  """
  def generate_entity(step_count \\ 0) do
    Entity.new(step_count)
  end

  @doc """
  Displays current registry state in a human-readable format.
  """
  def show_registry do
    Logger.info("=== REGISTRY STATE ===")
    
    registry_name = SimConfig.get(:registry, :name)
    
    case get_all_tiles() do
      [] ->
        Logger.info("No tiles registered")
      tiles ->
        Logger.info("Found #{length(tiles)} registered tiles:")
        Enum.each(tiles, fn {id, pid, type} ->
          Logger.info("  #{inspect(id)} -> #{inspect(pid)} (#{type})")
        end)
    end
    
    Logger.info("===================")
    :ok
  end

  @doc """
  Gets all tiles from the registry with their current state.
  """
  def get_all_tiles do
    children = DynamicSupervisor.which_children(Simulation.TileSupervisor)
    
    Enum.map(children, fn {_, pid, _, _} ->
      try do
        state = GenServer.call(pid, :get_state, 1000)
        {state.id, pid, state.type}
      rescue
        _ -> nil
      end
    end)
    |> Enum.filter(&(&1 != nil))
  end

  @doc """
  Inspects a specific tile's state by its coordinates.
  """
  def inspect_tile({x, y} = id) do
    registry_name = SimConfig.get(:registry, :name)
    
    case Registry.lookup(registry_name, id) do
      [{pid, _}] ->
        state = GenServer.call(pid, :get_state)
        Logger.info("=== TILE #{inspect(id)} ===")
        Logger.info("Type: #{state.type}")
        Logger.info("Config: #{inspect(state.config)}")
        Logger.info("Occupied by: #{inspect(state.occupied_by)}")
        Logger.info("Internal counter: #{state.internal_counter}")
        Logger.info("==================")
        {:ok, state}
      [] ->
        Logger.warn("No tile found at #{inspect(id)}")
        {:error, :not_found}
    end
  end

  @doc """
  Manually spawns an entity at a specific tile.
  """
  def spawn_entity_at({x, y} = id, step_count \\ 0) do
    registry_name = SimConfig.get(:registry, :name)
    
    case Registry.lookup(registry_name, id) do
      [{pid, _}] ->
        entity = Entity.new(step_count)
        GenServer.cast(pid, {:debug_spawn_entity, entity})
        Logger.info("Spawned entity #{entity.id} at tile #{inspect(id)}")
        {:ok, entity}
      [] ->
        Logger.error("Cannot spawn entity: no tile at #{inspect(id)}")
        {:error, :tile_not_found}
    end
  end

  @doc """
  Traces entity movement through the grid.
  """
  def trace_entities do
    pubsub_topic = SimConfig.get(:pubsub, :topic)
    Phoenix.PubSub.subscribe(Simulation.PubSub, pubsub_topic)
    
    Logger.info("Starting entity trace. Press Ctrl+C to stop...")
    
    receive_loop()
  end

  defp receive_loop do
    receive do
      {:entity_spawned, %{id: tile_id, entity: entity}} ->
        Logger.info("[SPAWN] Entity #{entity.id} spawned at #{inspect(tile_id)}")
        receive_loop()
        
      {:entity_moved, %{from_id: from, to_id: to, entity: entity}} ->
        Logger.info("[MOVE] Entity #{entity.id}: #{inspect(from)} -> #{inspect(to)}")
        receive_loop()
        
      {:entity_consumed, %{from_id: from, to_id: to, entity: entity}} ->
        Logger.info("[CONSUME] Entity #{entity.id} consumed at #{inspect(to)} (from #{inspect(from)})")
        receive_loop()
        
      {:tick, step} when rem(step, 10) == 0 ->
        Logger.info("[TICK] Step #{step}")
        receive_loop()
        
      _ ->
        receive_loop()
    end
  end

  @doc """
  Checks the health of the simulation system.
  """
  def health_check do
    Logger.info("=== SIMULATION HEALTH CHECK ===")
    
    # Check Registry
    registry_name = SimConfig.get(:registry, :name)
    registry_ok = Process.whereis(registry_name) != nil
    Logger.info("Registry (#{registry_name}): #{if registry_ok, do: "✓", else: "✗"}")
    
    # Check Clock
    clock_ok = Process.whereis(Simulation.Clock) != nil
    Logger.info("Clock: #{if clock_ok, do: "✓", else: "✗"}")
    
    # Check TileSupervisor
    supervisor_ok = Process.whereis(Simulation.TileSupervisor) != nil
    Logger.info("TileSupervisor: #{if supervisor_ok, do: "✓", else: "✗"}")
    
    # Check PubSub
    pubsub_ok = Process.whereis(Simulation.PubSub) != nil
    Logger.info("PubSub: #{if pubsub_ok, do: "✓", else: "✗"}")
    
    # Count tiles
    tiles = get_all_tiles()
    Logger.info("Registered tiles: #{length(tiles)}")
    
    # Check for source tiles
    sources = Enum.filter(tiles, fn {_, _, type} -> type == :source end)
    Logger.info("Source tiles: #{length(sources)}")
    
    # Check for sink tiles
    sinks = Enum.filter(tiles, fn {_, _, type} -> type == :sink end)
    Logger.info("Sink tiles: #{length(sinks)}")
    
    Logger.info("=============================")
    
    all_ok = registry_ok && clock_ok && supervisor_ok && pubsub_ok && length(tiles) > 0
    
    if all_ok do
      {:ok, "All systems operational"}
    else
      {:error, "Some systems are not operational"}
    end
  end

  @doc """
  Validates the current configuration.
  """
  def validate_config do
    case SimConfig.validate_config() do
      {:ok, _config} ->
        Logger.info("✓ Configuration is valid")
        :ok
      {:error, errors} ->
        Logger.error("✗ Configuration errors:")
        Enum.each(errors, fn error ->
          Logger.error("  - #{error}")
        end)
        {:error, errors}
    end
  end

  @doc """
  Shows current configuration values.
  """
  def show_config do
    config = SimConfig.get_config()
    Logger.info("=== CURRENT CONFIGURATION ===")
    Logger.info(inspect(config, pretty: true))
    Logger.info("===========================")
    :ok
  end

  # Legacy functions for backward compatibility
  def check_all do
    Logger.warn("check_all/0 is deprecated. Use health_check/0 instead")
    health_check()
  end
  
  def force_spawn do
    Logger.warn("force_spawn/0 is deprecated. Use spawn_entity_at/2 instead")
    spawn_entity_at({0, 0})
  end
end