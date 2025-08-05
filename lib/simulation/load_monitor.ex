defmodule Simulation.LoadMonitor do
  @moduledoc """
  Monitors system load and provides backpressure mechanisms.
  
  This module tracks:
  - Message queue lengths
  - Processing latency
  - System resource usage
  - Cache performance
  
  And provides backpressure by:
  - Slowing down entity spawning
  - Reducing tick frequency
  - Batching more aggressively
  """
  
  use GenServer
  require Logger
  
  alias Simulation.{StateCache, MessageBatcher}
  alias Simulation.Config.Simulation, as: SimConfig
  
  @monitor_interval 1000  # Check every second
  @high_load_threshold %{
    avg_queue_length: 100,
    cache_miss_rate: 20.0,  # Percentage
    batch_queue_size: 50
  }
  
  defstruct monitor_timer: nil,
            current_load: :normal,
            metrics_history: [],
            backpressure_active: false
  
  def start_link(opts \\ []) do
    GenServer.start_link(__MODULE__, opts, name: __MODULE__)
  end
  
  @doc """
  Get current system load level.
  """
  def get_load_level do
    GenServer.call(__MODULE__, :get_load_level)
  end
  
  @doc """
  Check if backpressure is currently active.
  """
  def backpressure_active? do
    GenServer.call(__MODULE__, :backpressure_active)
  end
  
  @doc """
  Get recent load metrics.
  """
  def get_metrics do
    GenServer.call(__MODULE__, :get_metrics)
  end
  
  @doc """
  Force a load check (for testing).
  """
  def check_load do
    GenServer.cast(__MODULE__, :check_load)
  end
  
  # GenServer callbacks
  
  @impl true
  def init(_opts) do
    timer_ref = Process.send_after(self(), :monitor_load, @monitor_interval)
    Logger.info("LoadMonitor: Started with #{@monitor_interval}ms monitoring interval")
    
    {:ok, %__MODULE__{monitor_timer: timer_ref}}
  end
  
  @impl true
  def handle_call(:get_load_level, _from, state) do
    {:reply, state.current_load, state}
  end
  
  @impl true
  def handle_call(:backpressure_active, _from, state) do
    {:reply, state.backpressure_active, state}
  end
  
  @impl true
  def handle_call(:get_metrics, _from, state) do
    recent_metrics = Enum.take(state.metrics_history, 10)
    {:reply, recent_metrics, state}
  end
  
  @impl true
  def handle_cast(:check_load, state) do
    new_state = check_system_load(state)
    {:noreply, new_state}
  end
  
  @impl true
  def handle_info(:monitor_load, state) do
    # Schedule next check
    timer_ref = Process.send_after(self(), :monitor_load, @monitor_interval)
    
    # Check current load
    new_state = check_system_load(state)
    |> Map.put(:monitor_timer, timer_ref)
    
    {:noreply, new_state}
  end
  
  # Private functions
  
  defp check_system_load(state) do
    metrics = collect_metrics()
    load_level = determine_load_level(metrics)
    
    # Apply backpressure if needed
    new_backpressure_state = manage_backpressure(load_level, state.backpressure_active)
    
    # Log significant load changes
    if load_level != state.current_load do
      Logger.info("LoadMonitor: Load changed from #{state.current_load} to #{load_level}")
      if new_backpressure_state != state.backpressure_active do
        Logger.info("LoadMonitor: Backpressure #{if new_backpressure_state, do: "activated", else: "deactivated"}")
      end
    end
    
    # Update metrics history (keep last 20 entries)
    new_history = [%{timestamp: System.monotonic_time(:millisecond), metrics: metrics, load: load_level} | state.metrics_history]
    |> Enum.take(20)
    
    %{state | 
      current_load: load_level,
      backpressure_active: new_backpressure_state,
      metrics_history: new_history
    }
  end
  
  defp collect_metrics do
    # Get tile process info
    tile_processes = DynamicSupervisor.which_children(Simulation.TileSupervisor)
    
    queue_lengths = Enum.map(tile_processes, fn {_, pid, _, _} ->
      case Process.info(pid, :message_queue_len) do
        {:message_queue_len, len} -> len
        nil -> 0
      end
    end)
    
    avg_queue_length = if length(queue_lengths) > 0 do
      Enum.sum(queue_lengths) / length(queue_lengths)
    else
      0.0
    end
    
    # Get cache stats
    cache_stats = StateCache.get_stats()
    cache_miss_rate = case cache_stats[:cache_hits] + cache_stats[:cache_misses] do
      0 -> 0.0
      total -> (cache_stats[:cache_misses] / total) * 100
    end
    
    # Get batch stats
    batch_stats = MessageBatcher.get_batch_stats()
    total_queued = batch_stats[:queued_transfers] + batch_stats[:queued_pubsub] + batch_stats[:queued_state_updates]
    
    %{
      tile_count: length(tile_processes),
      avg_queue_length: Float.round(avg_queue_length, 2),
      max_queue_length: Enum.max(queue_lengths ++ [0]),
      cache_miss_rate: Float.round(cache_miss_rate, 2),
      batch_queue_size: total_queued,
      cache_hits: cache_stats[:cache_hits] || 0,
      cache_misses: cache_stats[:cache_misses] || 0
    }
  end
  
  defp determine_load_level(metrics) do
    thresholds = @high_load_threshold
    
    high_load_indicators = [
      metrics[:avg_queue_length] > thresholds[:avg_queue_length],
      metrics[:cache_miss_rate] > thresholds[:cache_miss_rate],
      metrics[:batch_queue_size] > thresholds[:batch_queue_size]
    ]
    
    high_load_count = Enum.count(high_load_indicators, & &1)
    
    cond do
      high_load_count >= 2 -> :high
      high_load_count == 1 -> :medium
      true -> :normal
    end
  end
  
  defp manage_backpressure(:high, false) do
    # Activate backpressure
    apply_backpressure_measures()
    true
  end
  
  defp manage_backpressure(:normal, true) do
    # Deactivate backpressure
    remove_backpressure_measures()
    false
  end
  
  defp manage_backpressure(_, current_state), do: current_state
  
  defp apply_backpressure_measures do
    # Reduce tick frequency by 50%
    if Process.whereis(Simulation.Clock) do
      GenServer.cast(Simulation.Clock, {:adjust_tick_interval, 1.5})
    end
    
    # Force batch processing
    MessageBatcher.flush_batches()
    
    # Broadcast backpressure signal
    pubsub_topic = SimConfig.get(:pubsub, :topic)
    Phoenix.PubSub.broadcast(Simulation.PubSub, "#{pubsub_topic}:system", 
      {:backpressure_active, true})
    
    Logger.warn("LoadMonitor: Backpressure measures activated")
  end
  
  defp remove_backpressure_measures do
    # Restore normal tick frequency
    if Process.whereis(Simulation.Clock) do
      GenServer.cast(Simulation.Clock, {:adjust_tick_interval, 1.0})
    end
    
    # Broadcast backpressure signal
    pubsub_topic = SimConfig.get(:pubsub, :topic)
    Phoenix.PubSub.broadcast(Simulation.PubSub, "#{pubsub_topic}:system", 
      {:backpressure_active, false})
    
    Logger.info("LoadMonitor: Backpressure measures deactivated")
  end
end