defmodule Simulation.Performance do
  @moduledoc """
  Performance monitoring and benchmarking tools for the simulation.
  
  This module provides utilities to:
  - Benchmark state retrieval methods
  - Monitor cache performance
  - Profile message passing overhead
  - Measure LiveView update efficiency
  """
  
  require Logger
  alias Simulation.StateCache
  
  @doc """
  Benchmark different state retrieval methods.
  """
  def benchmark_state_retrieval(iterations \\ 100) do
    Logger.info("Performance: Starting state retrieval benchmark (#{iterations} iterations)")
    
    # Warm up the cache
    Simulation.get_grid_state_direct()
    Process.sleep(100)
    
    results = %{
      cached_retrieval: benchmark_function(fn -> Simulation.get_grid_state_alt() end, iterations),
      direct_retrieval: benchmark_function(fn -> Simulation.get_grid_state_direct() end, iterations),
      cache_only: benchmark_function(fn -> StateCache.get_all_states() end, iterations)
    }
    
    Logger.info("Performance: State retrieval benchmark results:")
    Enum.each(results, fn {method, {avg_time, total_time}} ->
      Logger.info("  #{method}: #{avg_time}ms avg, #{total_time}ms total")
    end)
    
    results
  end
  
  @doc """
  Monitor cache performance metrics.
  """
  def cache_performance_report do
    stats = StateCache.get_stats()
    hit_rate = case stats[:cache_hits] + stats[:cache_misses] do
      0 -> 0.0
      total -> (stats[:cache_hits] / total) * 100
    end
    
    report = %{
      cache_hit_rate: Float.round(hit_rate, 2),
      total_hits: stats[:cache_hits],
      total_misses: stats[:cache_misses],
      bulk_reads: stats[:bulk_reads],
      updates: stats[:updates]
    }
    
    Logger.info("Performance: Cache performance report:")
    Logger.info("  Hit rate: #{report[:cache_hit_rate]}%")
    Logger.info("  Total hits: #{report[:total_hits]}")
    Logger.info("  Total misses: #{report[:total_misses]}")
    Logger.info("  Bulk reads: #{report[:bulk_reads]}")
    Logger.info("  Updates: #{report[:updates]}")
    
    report
  end
  
  @doc """
  Benchmark PID cache vs Registry.select for message broadcasting.
  """
  def benchmark_broadcasting(iterations \\ 50) do
    Logger.info("Performance: Starting broadcasting benchmark (#{iterations} iterations)")
    
    registry_name = Simulation.Config.Simulation.get(:registry, :name)
    
    # Registry.select approach
    registry_time = benchmark_function(fn ->
      Registry.select(registry_name, [{{:"$1", :"$2", :_}, [], [:"$2"]}])
    end, iterations)
    
    # PID cache approach
    cache_time = benchmark_function(fn ->
      StateCache.get_all_pids()
    end, iterations)
    
    results = %{
      registry_select: registry_time,
      pid_cache: cache_time,
      improvement: calculate_improvement(registry_time, cache_time)
    }
    
    Logger.info("Performance: Broadcasting benchmark results:")
    Logger.info("  Registry.select: #{elem(registry_time, 0)}ms avg")
    Logger.info("  PID cache: #{elem(cache_time, 0)}ms avg")
    Logger.info("  Improvement: #{results[:improvement]}x faster")
    
    results
  end
  
  @doc """
  Profile message passing overhead during tick processing.
  """
  def profile_tick_processing(duration_seconds \\ 10) do
    Logger.info("Performance: Profiling tick processing for #{duration_seconds} seconds")
    
    start_time = System.monotonic_time(:millisecond)
    start_stats = StateCache.get_stats()
    
    # Wait for the profiling period
    Process.sleep(duration_seconds * 1000)
    
    end_time = System.monotonic_time(:millisecond)
    end_stats = StateCache.get_stats()
    
    total_time = end_time - start_time
    updates_delta = end_stats[:updates] - start_stats[:updates]
    
    profile = %{
      duration_ms: total_time,
      cache_updates: updates_delta,
      updates_per_second: Float.round(updates_delta / (total_time / 1000), 2),
      avg_update_time: if(updates_delta > 0, do: Float.round(total_time / updates_delta, 3), else: 0)
    }
    
    Logger.info("Performance: Tick processing profile:")
    Logger.info("  Duration: #{profile[:duration_ms]}ms")
    Logger.info("  Cache updates: #{profile[:cache_updates]}")
    Logger.info("  Updates/sec: #{profile[:updates_per_second]}")
    Logger.info("  Avg update time: #{profile[:avg_update_time]}ms")
    
    profile
  end
  
  @doc """
  Measure LiveView update efficiency by tracking message frequency.
  """
  def measure_liveview_efficiency(duration_seconds \\ 10) do
    topic = "#{Simulation.Config.Simulation.get(:pubsub, :topic)}:ui"
    
    # Subscribe to UI updates
    Phoenix.PubSub.subscribe(Simulation.PubSub, topic)
    
    Logger.info("Performance: Measuring LiveView efficiency for #{duration_seconds} seconds")
    
    start_time = System.monotonic_time(:millisecond)
    count = count_messages(0, start_time + (duration_seconds * 1000))
    end_time = System.monotonic_time(:millisecond)
    
    # Unsubscribe
    Phoenix.PubSub.unsubscribe(Simulation.PubSub, topic)
    
    total_time = end_time - start_time
    
    efficiency = %{
      duration_ms: total_time,
      ui_updates: count,
      updates_per_second: Float.round(count / (total_time / 1000), 2),
      avg_interval: if(count > 1, do: Float.round(total_time / count, 2), else: 0)
    }
    
    Logger.info("Performance: LiveView efficiency report:")
    Logger.info("  Duration: #{efficiency[:duration_ms]}ms")
    Logger.info("  UI updates received: #{efficiency[:ui_updates]}")
    Logger.info("  Updates/sec: #{efficiency[:updates_per_second]}")
    Logger.info("  Avg interval: #{efficiency[:avg_interval]}ms")
    
    efficiency
  end
  
  @doc """
  Run a comprehensive performance test suite.
  """
  def run_performance_suite do
    Logger.info("Performance: Starting comprehensive performance test suite")
    
    suite_results = %{
      timestamp: DateTime.utc_now(),
      state_retrieval: benchmark_state_retrieval(),
      cache_performance: cache_performance_report(),
      broadcasting: benchmark_broadcasting(),
      tick_processing: profile_tick_processing(5),
      liveview_efficiency: measure_liveview_efficiency(5)
    }
    
    Logger.info("Performance: Test suite completed")
    suite_results
  end
  
  # Private helper functions
  
  defp benchmark_function(fun, iterations) do
    times = for _ <- 1..iterations do
      {time_micro, _result} = :timer.tc(fun)
      time_micro / 1000  # Convert to milliseconds
    end
    
    total_time = Enum.sum(times)
    avg_time = Float.round(total_time / iterations, 3)
    
    {avg_time, Float.round(total_time, 3)}
  end
  
  defp calculate_improvement({old_avg, _}, {new_avg, _}) do
    if new_avg > 0 do
      Float.round(old_avg / new_avg, 2)
    else
      "infinite"
    end
  end
  
  defp count_messages(count, end_time) do
    if System.monotonic_time(:millisecond) >= end_time do
      count
    else
      receive do
        {:batch_state_update, _, _} ->
          count_messages(count + 1, end_time)
      after
        100 ->
          count_messages(count, end_time)
      end
    end
  end
end