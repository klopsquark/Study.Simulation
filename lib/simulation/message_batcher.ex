defmodule Simulation.MessageBatcher do
  @moduledoc """
  Batches messages for efficient processing and reduces message passing overhead.
  
  This module collects messages over short time windows and processes them in batches
  to reduce the overhead of individual GenServer calls and improve system throughput.
  """
  
  use GenServer
  require Logger
  
  alias Simulation.Config.Simulation, as: SimConfig
  
  # Batch configuration
  @batch_size 50
  @batch_timeout_ms 25  # Small timeout for low latency
  
  defstruct entity_transfers: [],
            pubsub_events: [],
            state_updates: %{},
            batch_timer: nil
  
  def start_link(opts \\ []) do
    GenServer.start_link(__MODULE__, opts, name: __MODULE__)
  end
  
  @doc """
  Queue an entity transfer for batched processing.
  """
  def queue_entity_transfer(from_tile, to_tile, entity) do
    GenServer.cast(__MODULE__, {:queue_transfer, from_tile, to_tile, entity})
  end
  
  @doc """
  Queue a PubSub event for batched broadcasting.
  """
  def queue_pubsub_event(event_type, payload) do
    GenServer.cast(__MODULE__, {:queue_pubsub, event_type, payload})
  end
  
  @doc """
  Queue a state update for batched cache updates.
  """
  def queue_state_update(tile_id, state) do
    GenServer.cast(__MODULE__, {:queue_state_update, tile_id, state})
  end
  
  @doc """
  Force immediate processing of all queued messages.
  """
  def flush_batches do
    GenServer.call(__MODULE__, :flush_batches)
  end
  
  @doc """
  Get current batch statistics.
  """
  def get_batch_stats do
    GenServer.call(__MODULE__, :get_stats)
  end
  
  # GenServer callbacks
  
  @impl true
  def init(_opts) do
    Logger.info("MessageBatcher: Started with batch_size=#{@batch_size}, timeout=#{@batch_timeout_ms}ms")
    {:ok, %__MODULE__{}}
  end
  
  @impl true
  def handle_cast({:queue_transfer, from_tile, to_tile, entity}, state) do
    transfer = %{from: from_tile, to: to_tile, entity: entity, timestamp: System.monotonic_time(:microsecond)}
    new_transfers = [transfer | state.entity_transfers]
    
    new_state = %{state | entity_transfers: new_transfers}
    |> maybe_start_batch_timer()
    |> maybe_process_if_full(:transfers)
    
    {:noreply, new_state}
  end
  
  @impl true
  def handle_cast({:queue_pubsub, event_type, payload}, state) do
    event = %{type: event_type, payload: payload, timestamp: System.monotonic_time(:microsecond)}
    new_events = [event | state.pubsub_events]
    
    new_state = %{state | pubsub_events: new_events}
    |> maybe_start_batch_timer()
    |> maybe_process_if_full(:pubsub)
    
    {:noreply, new_state}
  end
  
  @impl true
  def handle_cast({:queue_state_update, tile_id, tile_state}, state) do
    # For state updates, keep only the latest state per tile
    new_updates = Map.put(state.state_updates, tile_id, tile_state)
    
    new_state = %{state | state_updates: new_updates}
    |> maybe_start_batch_timer()
    |> maybe_process_if_full(:state_updates)
    
    {:noreply, new_state}
  end
  
  @impl true
  def handle_call(:flush_batches, _from, state) do
    new_state = process_all_batches(state)
    {:reply, :ok, new_state}
  end
  
  @impl true
  def handle_call(:get_stats, _from, state) do
    stats = %{
      queued_transfers: length(state.entity_transfers),
      queued_pubsub: length(state.pubsub_events),
      queued_state_updates: map_size(state.state_updates),
      timer_active: state.batch_timer != nil
    }
    {:reply, stats, state}
  end
  
  @impl true
  def handle_info(:batch_timeout, state) do
    Logger.debug("MessageBatcher: Processing batches due to timeout")
    new_state = process_all_batches(state)
    {:noreply, %{new_state | batch_timer: nil}}
  end
  
  # Private helper functions
  
  defp maybe_start_batch_timer(%{batch_timer: nil} = state) do
    timer_ref = Process.send_after(self(), :batch_timeout, @batch_timeout_ms)
    %{state | batch_timer: timer_ref}
  end
  defp maybe_start_batch_timer(state), do: state
  
  defp maybe_process_if_full(state, :transfers) do
    if length(state.entity_transfers) >= @batch_size do
      process_entity_transfers(state)
    else
      state
    end
  end
  
  defp maybe_process_if_full(state, :pubsub) do
    if length(state.pubsub_events) >= @batch_size do
      process_pubsub_events(state)
    else
      state
    end
  end
  
  defp maybe_process_if_full(state, :state_updates) do
    if map_size(state.state_updates) >= @batch_size do
      process_state_updates(state)
    else
      state
    end
  end
  
  defp process_all_batches(state) do
    # Cancel timer if active
    if state.batch_timer do
      Process.cancel_timer(state.batch_timer)
    end
    
    state
    |> process_entity_transfers()
    |> process_pubsub_events()
    |> process_state_updates()
    |> Map.put(:batch_timer, nil)
  end
  
  defp process_entity_transfers(%{entity_transfers: []} = state), do: state
  defp process_entity_transfers(state) do
    transfers = Enum.reverse(state.entity_transfers)  # Maintain order
    
    Logger.debug("MessageBatcher: Processing #{length(transfers)} entity transfers")
    
    # Group transfers by target tile for efficient processing
    grouped_transfers = Enum.group_by(transfers, fn transfer -> transfer.to end)
    
    # Process each group
    Enum.each(grouped_transfers, fn {to_tile_id, tile_transfers} ->
      registry_name = SimConfig.get(:registry, :name)
      case Registry.lookup(registry_name, to_tile_id) do
        [{to_pid, _}] ->
          # Send batch of transfers to the target tile
          GenServer.cast(to_pid, {:batch_entity_transfers, tile_transfers})
        [] ->
          Logger.debug("MessageBatcher: Target tile #{inspect(to_tile_id)} not found")
      end
    end)
    
    %{state | entity_transfers: []}
  end
  
  defp process_pubsub_events(%{pubsub_events: []} = state), do: state
  defp process_pubsub_events(state) do
    events = Enum.reverse(state.pubsub_events)  # Maintain order
    
    Logger.debug("MessageBatcher: Processing #{length(events)} PubSub events")
    
    # Group events by type for efficient broadcasting
    grouped_events = Enum.group_by(events, fn event -> event.type end)
    
    pubsub_topic = SimConfig.get(:pubsub, :topic)
    
    Enum.each(grouped_events, fn {event_type, type_events} ->
      payloads = Enum.map(type_events, fn event -> event.payload end)
      
      # Broadcast batch of events
      Phoenix.PubSub.broadcast(Simulation.PubSub, pubsub_topic, 
        {:batch_event, event_type, payloads})
    end)
    
    %{state | pubsub_events: []}
  end
  
  defp process_state_updates(state) when map_size(state.state_updates) == 0, do: state
  defp process_state_updates(state) do
    updates = state.state_updates
    
    Logger.debug("MessageBatcher: Processing #{map_size(updates)} state updates")
    
    # Send batch update to StateCache
    Simulation.StateCache.update_multiple_states(updates)
    
    %{state | state_updates: %{}}
  end
end