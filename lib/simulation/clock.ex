defmodule Simulation.Clock do
  @moduledoc """
  A GenServer that broadcasts a "tick" at a regular interval to all tiles.
  """
  use GenServer
  require Logger
  
  alias Simulation.Config.Simulation, as: SimConfig
  alias Simulation.StateCache

  def start_link(_opts) do
    GenServer.start_link(__MODULE__, %{}, name: __MODULE__)
  end

  @impl true
  def init(_opts) do
    config = SimConfig.clock_config()
    state = %{
      step_count: 0,
      tick_interval: config[:tick_interval],
      base_tick_interval: config[:tick_interval],  # Original interval for backpressure calculations
      enabled: config[:enabled]
    }
    
    if state.enabled do
      Process.send_after(self(), :tick, state.tick_interval)
    end
    
    {:ok, state}
  end

  @impl true
  def handle_info(:tick, state) do
    if state.enabled do
      Process.send_after(self(), :tick, state.tick_interval)
      broadcast_tick(state)
      
      # After tick processing, collect and broadcast state updates
      Process.send_after(self(), {:collect_and_broadcast_states, state.step_count}, 50)
    end
    {:noreply, %{state | step_count: state.step_count + 1}}
  end
  
  @impl true
  def handle_info({:collect_and_broadcast_states, step}, state) do
    # Collect states from cache and broadcast efficient updates
    cached_states = StateCache.get_all_states()
    
    if map_size(cached_states) > 0 do
      pubsub_config = SimConfig.pubsub_config()
      # Broadcast batched state update for LiveView
      Phoenix.PubSub.broadcast(Simulation.PubSub, "#{pubsub_config[:topic]}:ui", 
        {:batch_state_update, cached_states, step})
      
      if rem(step, 10) == 0 do
        Logger.debug("Clock: Broadcasted batch state update with #{map_size(cached_states)} tiles")
      end
    end
    
    {:noreply, state}
  end
  
  @impl true
  def handle_cast({:adjust_tick_interval, multiplier}, state) do
    new_interval = round(state.base_tick_interval * multiplier)
    Logger.info("Clock: Adjusting tick interval from #{state.tick_interval}ms to #{new_interval}ms (#{multiplier}x)")
    {:noreply, %{state | tick_interval: new_interval}}
  end

  defp broadcast_tick(state) do
    step = state.step_count
    pubsub_config = SimConfig.pubsub_config()
    Phoenix.PubSub.broadcast(Simulation.PubSub, pubsub_config[:topic], {:tick, step})

    # Use cached PIDs for efficient broadcasting (replaces Registry.select)
    try do
      pids = StateCache.get_all_pids()
      
      case pids do
        [] -> 
          if rem(step, 10) == 0 do
            Logger.debug("Clock tick #{step}: No tiles in PID cache")
          end
          :ok
        _ ->
          if rem(step, 10) == 0 do
            Logger.debug("Clock tick #{step}: Broadcasting to #{length(pids)} cached tiles")
          end
          Enum.each(pids, fn pid ->
            GenServer.cast(pid, {:tick, step})
          end)
      end
    rescue
      error ->
        Logger.error("Clock broadcast error: #{inspect(error)}")
        :ok
    end
  end
end