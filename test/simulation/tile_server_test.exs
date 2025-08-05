defmodule Simulation.TileServerTest do
  use Simulation.SimulationCase
  
  alias Simulation.{TileServer, Entity}

  describe "start_link/1" do
    test "starts a tile server process" do
      opts = [id: {0, 0}, type: :conveyor, config: %{direction: :east}]
      assert {:ok, pid} = TileServer.start_link(opts)
      assert Process.alive?(pid)
    end

    test "registers tile in Registry" do
      id = {1, 1}
      opts = [id: id, type: :conveyor, config: %{}]
      
      {:ok, _pid} = TileServer.start_link(opts)
      
      assert [{_pid, _}] = Registry.lookup(Simulation.Registry, id)
    end

    test "initializes with correct state" do
      opts = [id: {2, 2}, type: :delay, config: %{delay_time: 5}]
      {:ok, pid} = TileServer.start_link(opts)
      
      state = GenServer.call(pid, :get_state)
      
      assert state.id == {2, 2}
      assert state.type == :delay
      assert state.config == %{delay_time: 5}
      assert state.occupied_by == nil
      assert state.internal_counter == 0
    end
  end

  describe "source tile behavior" do
    setup do
      opts = [id: {0, 0}, type: :source, config: %{spawn_interval: 2, direction: :east}]
      {:ok, pid} = TileServer.start_link(opts)
      {:ok, pid: pid}
    end

    test "spawns entity after spawn interval", %{pid: pid} do
      # Subscribe to events
      Phoenix.PubSub.subscribe(Simulation.PubSub, "simulation:updates")
      
      # Send ticks until spawn interval is reached
      GenServer.cast(pid, {:tick, 0})
      GenServer.cast(pid, {:tick, 1})
      GenServer.cast(pid, {:tick, 2})
      
      # Should receive entity spawned event
      assert_receive {:entity_spawned, %{id: {0, 0}, entity: entity}}, 500
      assert %Entity{} = entity
      
      # Check tile state
      state = GenServer.call(pid, :get_state)
      assert state.occupied_by == entity
    end
  end

  describe "conveyor tile behavior" do
    setup do
      # Create a simple two-tile setup
      source_opts = [id: {0, 0}, type: :source, config: %{direction: :east, spawn_interval: 1}]
      conveyor_opts = [id: {1, 0}, type: :conveyor, config: %{direction: :east}]
      
      {:ok, source_pid} = TileServer.start_link(source_opts)
      {:ok, conveyor_pid} = TileServer.start_link(conveyor_opts)
      
      {:ok, source_pid: source_pid, conveyor_pid: conveyor_pid}
    end

    test "accepts entity from neighbor", %{conveyor_pid: conveyor_pid} do
      entity = Entity.new(0)
      
      # Manually send entity to conveyor
      GenServer.cast(conveyor_pid, {:try_accept_entity, entity, self()})
      
      # Should receive acceptance
      assert_receive :entity_accepted, 500
      
      # Check conveyor state
      state = GenServer.call(conveyor_pid, :get_state)
      assert state.occupied_by == entity
    end

    test "moves entity immediately on next tick", %{source_pid: source_pid, conveyor_pid: conveyor_pid} do
      # Subscribe to events
      Phoenix.PubSub.subscribe(Simulation.PubSub, "simulation:updates")
      
      # Spawn entity at source
      GenServer.cast(source_pid, {:tick, 0})
      GenServer.cast(source_pid, {:tick, 1})
      
      assert_receive {:entity_spawned, _}, 500
      
      # Entity should move to conveyor
      GenServer.cast(source_pid, {:tick, 2})
      
      assert_receive {:entity_moved, %{from_id: {0, 0}, to_id: {1, 0}}}, 500
    end
  end

  describe "delay tile behavior" do
    setup do
      opts = [id: {0, 0}, type: :delay, config: %{delay_time: 3, direction: :east}]
      {:ok, pid} = TileServer.start_link(opts)
      {:ok, pid: pid}
    end

    test "holds entity for configured delay", %{pid: pid} do
      entity = Entity.new(0)
      
      # Place entity on delay tile
      GenServer.cast(pid, {:try_accept_entity, entity, self()})
      assert_receive :entity_accepted, 500
      
      # Entity should not move immediately
      GenServer.cast(pid, {:tick, 1})
      state = GenServer.call(pid, :get_state)
      assert state.occupied_by == entity
      assert state.internal_counter == 1
      
      # Still holding after 2 ticks
      GenServer.cast(pid, {:tick, 2})
      state = GenServer.call(pid, :get_state)
      assert state.occupied_by == entity
      assert state.internal_counter == 2
      
      # Should try to move after 3 ticks
      GenServer.cast(pid, {:tick, 3})
      state = GenServer.call(pid, :get_state)
      assert state.internal_counter == 3
    end
  end

  describe "sink tile behavior" do
    setup do
      sink_opts = [id: {2, 0}, type: :sink, config: %{}]
      {:ok, sink_pid} = TileServer.start_link(sink_opts)
      {:ok, sink_pid: sink_pid}
    end

    test "consumes entities", %{sink_pid: sink_pid} do
      # Subscribe to events
      Phoenix.PubSub.subscribe(Simulation.PubSub, "simulation:updates")
      
      entity = Entity.new(0)
      
      # Send entity to sink
      GenServer.cast(sink_pid, {:try_accept_entity, entity, self()})
      
      # Should receive acceptance and consumption event
      assert_receive :entity_accepted, 500
      assert_receive {:entity_consumed, %{to_id: {2, 0}, entity: ^entity}}, 500
      
      # Sink should not hold the entity
      state = GenServer.call(sink_pid, :get_state)
      assert state.occupied_by == nil
    end
  end

  describe "occupied tile behavior" do
    setup do
      opts = [id: {0, 0}, type: :conveyor, config: %{direction: :east}]
      {:ok, pid} = TileServer.start_link(opts)
      
      # Occupy the tile
      entity = Entity.new(0)
      GenServer.cast(pid, {:try_accept_entity, entity, self()})
      assert_receive :entity_accepted
      
      {:ok, pid: pid, entity: entity}
    end

    test "rejects new entities when occupied", %{pid: pid} do
      new_entity = Entity.new(1)
      
      # Try to send another entity
      GenServer.cast(pid, {:try_accept_entity, new_entity, self()})
      
      # Should not receive acceptance
      refute_receive :entity_accepted, 100
      
      # Original entity should still be there
      state = GenServer.call(pid, :get_state)
      assert state.occupied_by.id != new_entity.id
    end
  end
end