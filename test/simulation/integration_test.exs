defmodule Simulation.IntegrationTest do
  use Simulation.SimulationCase
  
  alias Simulation.Entity

  describe "full simulation flow" do
    test "entity flows from source to sink in simple grid" do
      # Subscribe to events
      Phoenix.PubSub.subscribe(Simulation.PubSub, "simulation:updates")
      
      # Create simple grid: source -> conveyor -> sink
      tiles = [
        [id: {0, 0}, type: :source, config: %{direction: :east, spawn_interval: 2}],
        [id: {1, 0}, type: :conveyor, config: %{direction: :east}],
        [id: {2, 0}, type: :sink, config: %{}]
      ]
      
      assert :ok = create_test_grid(tiles)
      
      # Wait for tiles to be registered
      assert wait_for_tile({0, 0})
      assert wait_for_tile({1, 0})
      assert wait_for_tile({2, 0})
      
      # Simulate ticks until entity is spawned
      send_tick(0)
      send_tick(1)
      send_tick(2)
      
      # Should receive entity spawned event
      assert_receive {:entity_spawned, %{id: {0, 0}, entity: entity}}, 1000
      
      # Continue ticking to move entity
      send_tick(3)
      assert_receive {:entity_moved, %{from_id: {0, 0}, to_id: {1, 0}, entity: ^entity}}, 1000
      
      send_tick(4)
      assert_receive {:entity_moved, %{from_id: {1, 0}, to_id: {2, 0}, entity: ^entity}}, 1000
      assert_receive {:entity_consumed, %{to_id: {2, 0}, entity: ^entity}}, 1000
    end

    test "multiple entities can flow through the system" do
      Phoenix.PubSub.subscribe(Simulation.PubSub, "simulation:updates")
      
      # Create grid with fast spawning
      tiles = [
        [id: {0, 0}, type: :source, config: %{direction: :east, spawn_interval: 1}],
        [id: {1, 0}, type: :conveyor, config: %{direction: :east}],
        [id: {2, 0}, type: :conveyor, config: %{direction: :east}],
        [id: {3, 0}, type: :sink, config: %{}]
      ]
      
      assert :ok = create_test_grid(tiles)
      
      # Wait for all tiles
      Enum.each(0..3, fn x ->
        assert wait_for_tile({x, 0})
      end)
      
      # Run simulation for several ticks
      entities_spawned = []
      entities_consumed = []
      
      for step <- 0..10 do
        send_tick(step)
        
        # Collect events
        receive do
          {:entity_spawned, %{entity: entity}} ->
            entities_spawned = [entity | entities_spawned]
          {:entity_consumed, %{entity: entity}} ->
            entities_consumed = [entity | entities_consumed]
        after
          50 -> :ok
        end
      end
      
      # Should have spawned multiple entities
      assert length(entities_spawned) > 0
      
      # Some should have been consumed
      assert length(entities_consumed) > 0
    end

    test "delay tiles hold entities for correct duration" do
      Phoenix.PubSub.subscribe(Simulation.PubSub, "simulation:updates")
      
      tiles = [
        [id: {0, 0}, type: :source, config: %{direction: :east, spawn_interval: 1}],
        [id: {1, 0}, type: :delay, config: %{direction: :east, delay_time: 3}],
        [id: {2, 0}, type: :sink, config: %{}]
      ]
      
      assert :ok = create_test_grid(tiles)
      
      # Wait for tiles
      assert wait_for_tile({0, 0})
      assert wait_for_tile({1, 0})
      assert wait_for_tile({2, 0})
      
      # Spawn entity
      send_tick(0)
      send_tick(1)
      
      assert_receive {:entity_spawned, %{entity: entity}}, 500
      
      # Move to delay tile
      send_tick(2)
      assert_receive {:entity_moved, %{from_id: {0, 0}, to_id: {1, 0}}}, 500
      
      # Entity should be held at delay tile
      delay_state = get_tile_state({1, 0})
      assert delay_state.occupied_by != nil
      
      # Tick through delay period
      send_tick(3)  # counter = 1
      send_tick(4)  # counter = 2
      send_tick(5)  # counter = 3, should try to move
      
      # Entity should move to sink
      assert_receive {:entity_moved, %{from_id: {1, 0}, to_id: {2, 0}}}, 500
      assert_receive {:entity_consumed, %{entity: ^entity}}, 500
    end
  end

  describe "grid layouts" do
    test "can create and run winding path layout" do
      Phoenix.PubSub.subscribe(Simulation.PubSub, "simulation:updates")
      
      # Get winding path layout
      {:ok, layout_tiles} = Simulation.Config.Grid.get_layout(:winding_path)
      
      # Convert to grid config format
      grid_config = Enum.map(layout_tiles, fn tile ->
        config = Map.take(tile, [:direction, :delay]) |> Enum.into(%{})
        [id: {tile.x, tile.y}, type: tile.type, config: config]
      end)
      
      assert :ok = Simulation.create_grid(grid_config)
      
      # Verify source and sink exist
      assert wait_for_tile({0, 0})  # source
      assert wait_for_tile({3, 2})  # sink
      
      # Run a few ticks to verify it works
      for step <- 0..5, do: send_tick(step)
      
      # Should eventually spawn an entity
      assert_receive {:entity_spawned, _}, 3000
    end
  end

  describe "error handling" do
    test "system continues when tile crashes" do
      # Create grid
      tiles = [
        [id: {0, 0}, type: :source, config: %{direction: :east, spawn_interval: 2}],
        [id: {1, 0}, type: :conveyor, config: %{direction: :east}],
        [id: {2, 0}, type: :sink, config: %{}]
      ]
      
      assert :ok = create_test_grid(tiles)
      assert wait_for_tile({1, 0})
      
      # Get conveyor PID and kill it
      [{conveyor_pid, _}] = Registry.lookup(Simulation.Registry, {1, 0})
      Process.exit(conveyor_pid, :kill)
      
      # Tile should no longer be in registry
      Process.sleep(100)
      assert [] = Registry.lookup(Simulation.Registry, {1, 0})
      
      # Other tiles should still work
      assert [{_, _}] = Registry.lookup(Simulation.Registry, {0, 0})
      assert [{_, _}] = Registry.lookup(Simulation.Registry, {2, 0})
    end
  end
end