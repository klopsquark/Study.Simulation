defmodule Simulation.TileServer do
  @moduledoc """
  A GenServer representing a single tile in the simulation grid.
  """
  use GenServer
  alias Simulation.{Entity, Registry}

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
    {:ok, state}
  end

  @impl true
  def handle_call(:get_state, _from, state) do
    {:reply, state, state}
  end

  @impl true
  def handle_cast({:tick, step_count}, state) do
    new_state =
      case {state.type, state.occupied_by} do
        {type, %Entity{}} when type in [:conveyor, :delay] ->
          handle_occupied_tick(state)
        {:source, nil} ->
          handle_source_spawn(state, step_count)
        _ ->
          state
      end
    {:noreply, new_state}
  end

  @impl true
  def handle_cast({:try_accept_entity, entity, from_pid}, state) do
    if state.occupied_by == nil do
      GenServer.cast(from_pid, :entity_accepted)
      new_state = accept_entity(state, entity, from_pid)
      {:noreply, new_state}
    else
      {:noreply, state}
    end
  end

  @impl true
  def handle_cast(:entity_accepted, state) do
    new_state = %{state | occupied_by: nil, internal_counter: 0}
    {:noreply, new_state}
  end

  defp handle_occupied_tick(state) do
    delay_time = Map.get(state.config, :delay_time, 1)

    if state.internal_counter >= delay_time do
      try_move_entity(state)
      state
    else
      %{state | internal_counter: state.internal_counter + 1}
    end
  end

  defp handle_source_spawn(state, step_count) do
    spawn_interval = Map.get(state.config, :spawn_interval, 5)

    if state.internal_counter >= spawn_interval do
      entity = Entity.new(step_count)
      payload = %{id: state.id, entity: entity}
      Phoenix.PubSub.broadcast(pubsub(), "sim_events", {:entity_spawned, payload})
      %{state | occupied_by: entity, internal_counter: 0}
    else
      %{state | internal_counter: state.internal_counter + 1}
    end
  end

  defp accept_entity(state, entity, from_pid) do
    {:ok, %{id: from_id}} = GenServer.call(from_pid, :get_state)
    payload = %{from_id: from_id, to_id: state.id, entity: entity}

    case state.type do
      :sink ->
        Phoenix.PubSub.broadcast(pubsub(), "sim_events", {:entity_consumed, payload})
        %{state | occupied_by: nil, internal_counter: 0}
      _ ->
        Phoenix.PubSub.broadcast(pubsub(), "sim_events", {:entity_moved, payload})
        %{state | occupied_by: entity, internal_counter: 0}
    end
  end

  defp try_move_entity(%{id: id, config: config, occupied_by: entity}) do
    direction = Map.get(config, :direction, :north)
    neighbor_id = calculate_neighbor_id(id, direction)

    if neighbor_pid = GenServer.whereis(via_tuple(neighbor_id)) do
      GenServer.cast(neighbor_pid, {:try_accept_entity, entity, self()})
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

  defp via_tuple(id), do: {:via, Registry, {Simulation.Registry, id}}
end
