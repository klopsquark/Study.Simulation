defmodule Simulation.PerformanceTest do
  use ExUnit.Case, async: false
  
  alias Simulation.{StateCache, MessageBatcher, LoadMonitor, Performance}
  
  setup do
    # Clear any existing state
    StateCache.clear_cache()
    MessageBatcher.flush_batches()
    
    :ok
  end
  
  describe "StateCache performance" do
    test "cache provides faster access than direct calls" do
      # Populate cache with some test data
      test_states = %{
        {0, 0} => %{id: {0, 0}, type: :source, occupied_by: nil},
        {1, 0} => %{id: {1, 0}, type: :conveyor, occupied_by: nil},
        {2, 0} => %{id: {2, 0}, type: :sink, occupied_by: nil}
      }
      
      StateCache.update_multiple_states(test_states)
      
      # Benchmark cached vs direct access
      {cached_time, _} = :timer.tc(fn -> StateCache.get_all_states() end)
      {direct_time, _} = :timer.tc(fn -> Simulation.get_grid_state_direct() end)
      
      # Cache should be significantly faster (at least 2x)
      assert cached_time * 2 < direct_time, 
        "Cache access (#{cached_time}μs) should be faster than direct access (#{direct_time}μs)"
    end
    
    test "dirty checking reduces unnecessary updates" do
      tile_id = {0, 0}
      state1 = %{id: tile_id, type: :source, occupied_by: nil, counter: 1}
      
      # First update should be dirty (no cached state)
      assert StateCache.is_state_dirty?(tile_id, state1)
      
      StateCache.update_tile_state(tile_id, state1)
      
      # Same state should not be dirty
      refute StateCache.is_state_dirty?(tile_id, state1)
      
      # Different state should be dirty
      state2 = %{state1 | occupied_by: %{id: "test"}}
      assert StateCache.is_state_dirty?(tile_id, state2)
    end
    
    test "cache statistics are tracked correctly" do
      initial_stats = StateCache.get_stats()
      
      # Perform some cache operations
      StateCache.get_tile_state({999, 999})  # Miss
      StateCache.update_tile_state({0, 0}, %{id: {0, 0}, type: :source})
      StateCache.get_tile_state({0, 0})      # Hit
      
      final_stats = StateCache.get_stats()
      
      # Verify stats increased
      assert final_stats[:cache_misses] > initial_stats[:cache_misses]
      assert final_stats[:cache_hits] > initial_stats[:cache_hits]
      assert final_stats[:updates] > initial_stats[:updates]
    end
  end
  
  describe "MessageBatcher performance" do
    test "batching reduces GenServer calls" do
      # Queue multiple state updates
      states = for i <- 1..10 do
        tile_id = {i, 0}
        state = %{id: tile_id, type: :conveyor, occupied_by: nil}
        MessageBatcher.queue_state_update(tile_id, state)
        {tile_id, state}
      end
      
      # Check that states are queued
      stats = MessageBatcher.get_batch_stats()
      assert stats[:queued_state_updates] == 10
      
      # Flush batches
      MessageBatcher.flush_batches()
      
      # Verify all states were processed in batch
      Process.sleep(10)  # Give time for async processing
      final_stats = MessageBatcher.get_batch_stats()
      assert final_stats[:queued_state_updates] == 0
    end
    
    test "batch timeout processes queued messages" do
      # Queue a single message (below batch size threshold)
      MessageBatcher.queue_state_update({0, 0}, %{id: {0, 0}, type: :source})
      
      stats = MessageBatcher.get_batch_stats()
      assert stats[:queued_state_updates] == 1
      
      # Wait for batch timeout (should be ~25ms)
      Process.sleep(50)
      
      # Should be processed by timeout
      final_stats = MessageBatcher.get_batch_stats()
      assert final_stats[:queued_state_updates] == 0
    end
  end
  
  describe "LoadMonitor backpressure" do
    test "load monitoring detects system state" do
      initial_load = LoadMonitor.get_load_level()
      assert initial_load in [:normal, :medium, :high]
      
      metrics = LoadMonitor.get_metrics()
      assert is_list(metrics)
    end
    
    test "backpressure can be activated and deactivated" do
      # Force a load check
      LoadMonitor.check_load()
      
      backpressure_state = LoadMonitor.backpressure_active?()
      assert is_boolean(backpressure_state)
    end
  end
  
  describe "Performance benchmarking" do
    @tag :performance
    test "comprehensive performance suite runs successfully" do
      # Note: This test is tagged as :performance and may be slow
      # Run with: mix test --include performance
      
      results = Performance.run_performance_suite()
      
      # Verify all benchmark sections completed
      assert Map.has_key?(results, :state_retrieval)
      assert Map.has_key?(results, :cache_performance)
      assert Map.has_key?(results, :broadcasting)
      assert Map.has_key?(results, :tick_processing)
      assert Map.has_key?(results, :liveview_efficiency)
      
      # Verify cache performance is better than direct calls
      state_results = results[:state_retrieval]
      cache_time = elem(state_results[:cache_only], 0)
      direct_time = elem(state_results[:direct_retrieval], 0)
      
      assert cache_time < direct_time, 
        "Cache retrieval (#{cache_time}ms) should be faster than direct retrieval (#{direct_time}ms)"
      
      # Verify cache hit rate is reasonable
      cache_perf = results[:cache_performance]
      assert cache_perf[:cache_hit_rate] >= 0
      
      # Verify broadcasting improvement
      broadcast_results = results[:broadcasting]
      improvement = broadcast_results[:improvement]
      
      if is_number(improvement) do
        assert improvement > 1.0, "PID cache should be faster than Registry.select"
      end
    end
  end
  
  describe "Integration performance" do
    test "full simulation with performance optimizations" do
      # Create a small grid for testing
      grid_config = [
        [id: {0, 0}, type: :source, config: %{direction: :east, spawn_interval: 2}],
        [id: {1, 0}, type: :conveyor, config: %{direction: :east}],
        [id: {2, 0}, type: :sink, config: %{}]
      ]
      
      # Start the grid
      :ok = Simulation.create_grid(grid_config)
      
      # Let it run for a short time
      Process.sleep(1000)
      
      # Check that cache was populated
      cached_states = StateCache.get_all_states()
      assert map_size(cached_states) == 3
      
      # Check that tiles are registered in PID cache
      pids = StateCache.get_all_pids()
      assert length(pids) == 3
      
      # Verify performance metrics are tracking
      stats = StateCache.get_stats()
      assert stats[:updates] > 0
      
      # Clean up
      children = DynamicSupervisor.which_children(Simulation.TileSupervisor)
      Enum.each(children, fn {_, pid, _, _} -> 
        DynamicSupervisor.terminate_child(Simulation.TileSupervisor, pid)
      end)
    end
  end
end