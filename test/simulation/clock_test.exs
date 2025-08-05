defmodule Simulation.ClockTest do
  use ExUnit.Case
  
  alias Simulation.Clock

  setup do
    # Ensure clean state before each test
    if pid = Process.whereis(Clock) do
      GenServer.stop(pid)
    end
    :ok
  end

  describe "start_link/1" do
    test "starts the clock process" do
      assert {:ok, pid} = Clock.start_link([])
      assert Process.alive?(pid)
      assert Process.whereis(Clock) == pid
    end

    test "registers under the module name" do
      {:ok, _pid} = Clock.start_link([])
      assert Process.whereis(Clock) != nil
    end
  end

  describe "tick behavior" do
    test "broadcasts tick messages" do
      # Subscribe to PubSub to receive tick messages
      Phoenix.PubSub.subscribe(Simulation.PubSub, "simulation:updates")
      
      {:ok, _pid} = Clock.start_link([])
      
      # Wait for at least one tick (default is 500ms)
      assert_receive {:tick, step}, 1000
      assert is_integer(step)
      assert step >= 0
    end

    test "increments step count on each tick" do
      Phoenix.PubSub.subscribe(Simulation.PubSub, "simulation:updates")
      
      {:ok, _pid} = Clock.start_link([])
      
      # Collect a few ticks
      assert_receive {:tick, step1}, 1000
      assert_receive {:tick, step2}, 1000
      assert_receive {:tick, step3}, 1000
      
      assert step2 == step1 + 1
      assert step3 == step2 + 1
    end
  end

  describe "configuration" do
    test "uses configured tick interval" do
      # This test verifies the clock respects the configuration
      # by checking the state after initialization
      {:ok, pid} = Clock.start_link([])
      
      state = :sys.get_state(pid)
      assert state.tick_interval == 500  # Default from config
      assert state.enabled == true
    end
  end
end