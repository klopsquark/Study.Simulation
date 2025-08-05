defmodule Simulation.TileServer do
  @moduledoc """
  A GenServer representing a single tile in the simulation grid.
  """
  use GenServer
  require Logger
  
  alias Simulation.Entity
  alias Simulation.Config.Simulation, as: SimConfig
  alias Simulation.StateCache

  defstruct id: nil,
            type: :conveyor,
            config: %{},
            occupied_by: nil,
            internal_counter: 0

  defp pubsub(), do: Simulation.PubSub

  def start_link(opts) do
    id = Keyword.fetch!(opts, :id)
    GenServer.start_link(__MODULE__, opts, name: via_tuple(id))
  end

  @impl true
  def init(opts) do
    state = %__MODULE__{
      id: Keyword.fetch!(opts, :id),
      type: Keyword.get(opts, :type, :conveyor),
      config: Keyword.get(opts, :config, %{})
    }
    
    # Register ourselves in the PID cache for efficient broadcasting
    StateCache.register_tile_pid(state.id, self())
    
    # Also populate initial state in cache
    StateCache.update_tile_state(state.id, state)
    
    {:ok, state}
  end

  @impl true
  def handle_call(:get_state, _from, state) do
    {:reply, state, state}
  end

  @impl true
  def handle_cast({:tick, step_count}, state) do
    # Debug: log tick for source tile
    if state.type == :source and rem(step_count, 10) == 0 do
      Logger.debug("Source tile #{inspect(state.id)} received tick #{step_count}, occupied: #{state.occupied_by != nil}")
    end
    
    new_state =
      case {state.type, state.occupied_by} do
        {type, %Entity{}} when type in [:conveyor, :delay] ->
          handle_occupied_tick(state)
        {:source, nil} ->
          handle_source_spawn(state, step_count)
        {:source, %Entity{}} ->
          # Source with entity should try to move it
          handle_occupied_tick(state)
        _ ->
          state
      end
    
    # Update cache if state changed
    update_cache_if_changed(state, new_state)
    
    {:noreply, new_state}
  end

  @impl true
  def handle_cast({:try_accept_entity, entity, from_pid}, state) do
    if state.occupied_by == nil do
      Logger.debug("Tile #{inspect(state.id)} accepting entity from #{inspect(from_pid)}")
      GenServer.cast(from_pid, :entity_accepted)
      new_state = accept_entity(state, entity, from_pid)
      
      # Update cache for state change
      update_cache_if_changed(state, new_state)
      
      {:noreply, new_state}
    else
      Logger.debug("Tile #{inspect(state.id)} is occupied, rejecting entity")
      {:noreply, state}
    end
  end

  @impl true
  def handle_cast(:entity_accepted, state) do
    Logger.debug("Tile #{inspect(state.id)} received entity_accepted, clearing entity")
    new_state = %{state | occupied_by: nil, internal_counter: 0}
    
    # Update cache for state change
    update_cache_if_changed(state, new_state)
    
    {:noreply, new_state}
  end

  defp handle_occupied_tick(state) do
    delay_time = case state.type do
      :delay -> Map.get(state.config, :delay_time, SimConfig.get(:tile, :delay_default))
      _ -> 0  # Conveyors move immediately
    end

    if state.internal_counter >= delay_time do
      Logger.debug("Tile #{inspect(state.id)} (#{state.type}) ready to move entity after #{state.internal_counter} ticks")
      try_move_entity(state)
      # Keep the state as is - entity will be cleared when we receive :entity_accepted
      state
    else
      %{state | internal_counter: state.internal_counter + 1}
    end
  end

  defp handle_source_spawn(state, step_count) do
    spawn_interval = Map.get(state.config, :spawn_interval, SimConfig.get(:entity, :spawn_interval))

    if state.internal_counter >= spawn_interval do
      entity = Entity.new(step_count)
      payload = %{id: state.id, entity: entity}
      Logger.debug("Source #{inspect(state.id)} spawning entity #{inspect(entity.id)}")
      pubsub_topic = SimConfig.get(:pubsub, :topic)
      Phoenix.PubSub.broadcast(pubsub(), pubsub_topic, {:entity_spawned, payload})
      %{state | occupied_by: entity, internal_counter: 0}
    else
      %{state | internal_counter: state.internal_counter + 1}
    end
  end

  defp accept_entity(state, entity, from_pid) do
    from_state = GenServer.call(from_pid, :get_state)
    payload = %{from_id: from_state.id, to_id: state.id, entity: entity}

    case state.type do
      :sink ->
        pubsub_topic = SimConfig.get(:pubsub, :topic)
        Phoenix.PubSub.broadcast(pubsub(), pubsub_topic, {:entity_consumed, payload})
        %{state | occupied_by: nil, internal_counter: 0}
      _ ->
        pubsub_topic = SimConfig.get(:pubsub, :topic)
        Phoenix.PubSub.broadcast(pubsub(), pubsub_topic, {:entity_moved, payload})
        %{state | occupied_by: entity, internal_counter: 0}
    end
  end

  defp try_move_entity(%{id: id, config: config, occupied_by: entity}) do
    direction = Map.get(config, :direction, :north)
    neighbor_id = calculate_neighbor_id(id, direction)

    registry_name = SimConfig.get(:registry, :name)
    case Registry.lookup(registry_name, neighbor_id) do
      [{neighbor_pid, _}] ->
        Logger.debug("Tile #{inspect(id)} attempting to move entity to #{inspect(neighbor_id)}")
        GenServer.cast(neighbor_pid, {:try_accept_entity, entity, self()})
      [] ->
        Logger.debug("Tile #{inspect(id)} has no neighbor at #{inspect(neighbor_id)}")
        :ok  # No neighbor found
    end
  end

  defp calculate_neighbor_id({x, y}, direction) do
    case direction do
      :north -> {x, y - 1}
      :east -> {x + 1, y}
      :south -> {x, y + 1}
      :west -> {x - 1, y}
    end
  end

  defp via_tuple(id) do
    registry_name = SimConfig.get(:registry, :name)
    {:via, Registry, {registry_name, id}}
  end
  
  # Cache management helper
  defp update_cache_if_changed(old_state, new_state) do
    if StateCache.is_state_dirty?(old_state.id, new_state) do
      StateCache.update_tile_state(old_state.id, new_state)
    end
  end
  
  @impl true
  def terminate(_reason, state) do
    # Clean up cache entries
    StateCache.unregister_tile_pid(state.id)
    StateCache.invalidate_tile(state.id)
    :ok
  end
end