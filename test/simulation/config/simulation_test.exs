defmodule Simulation.Config.SimulationTest do
  use ExUnit.Case, async: true
  
  alias Simulation.Config.Simulation, as: SimConfig

  describe "get_config/0" do
    test "returns default configuration" do
      config = SimConfig.get_config()
      
      assert is_map(config)
      assert Map.has_key?(config, :clock)
      assert Map.has_key?(config, :grid)
      assert Map.has_key?(config, :entity)
      assert Map.has_key?(config, :tile)
      assert Map.has_key?(config, :pubsub)
      assert Map.has_key?(config, :registry)
    end
  end

  describe "get/1" do
    test "retrieves top-level configuration values" do
      assert is_map(SimConfig.get(:clock))
      assert is_map(SimConfig.get(:grid))
      assert is_map(SimConfig.get(:entity))
    end

    test "returns nil for non-existent keys" do
      assert is_nil(SimConfig.get(:non_existent))
    end
  end

  describe "get/2" do
    test "retrieves nested configuration values" do
      assert SimConfig.get(:clock, :tick_interval) == 500
      assert SimConfig.get(:grid, :width) == 10
      assert SimConfig.get(:entity, :spawn_interval) == 3
    end

    test "returns nil for non-existent nested keys" do
      assert is_nil(SimConfig.get(:clock, :non_existent))
      assert is_nil(SimConfig.get(:non_existent, :key))
    end
  end

  describe "specific config getters" do
    test "clock_config/0 returns clock configuration" do
      config = SimConfig.clock_config()
      assert config[:tick_interval] == 500
      assert config[:enabled] == true
    end

    test "grid_config/0 returns grid configuration" do
      config = SimConfig.grid_config()
      assert config[:width] == 10
      assert config[:height] == 10
      assert config[:default_layout] == :winding_path
    end

    test "entity_config/0 returns entity configuration" do
      config = SimConfig.entity_config()
      assert config[:spawn_interval] == 3
      assert config[:id_length] == 8
    end

    test "tile_config/0 returns tile configuration" do
      config = SimConfig.tile_config()
      assert config[:delay_default] == 5
      assert config[:conveyor_transfer_immediate] == true
    end

    test "pubsub_config/0 returns pubsub configuration" do
      config = SimConfig.pubsub_config()
      assert config[:topic] == "simulation:updates"
    end

    test "registry_config/0 returns registry configuration" do
      config = SimConfig.registry_config()
      assert config[:name] == Simulation.Registry
    end
  end

  describe "validate_config/0" do
    test "validates default configuration successfully" do
      assert {:ok, _config} = SimConfig.validate_config()
    end

    test "validates clock configuration" do
      base_config = SimConfig.get_config()
      
      valid_clock = %{tick_interval: 1000, enabled: true}
      valid_config = %{base_config | clock: valid_clock}
      assert {:ok, _} = SimConfig.validate_config(valid_config)

      invalid_clock = %{tick_interval: 50, enabled: true}
      invalid_config = %{base_config | clock: invalid_clock}
      assert {:error, reasons} = SimConfig.validate_config(invalid_config)
      assert "Clock tick_interval must be at least 100ms" in reasons
    end

    test "validates grid configuration" do
      base_config = SimConfig.get_config()
      
      valid_grid = %{width: 5, height: 5, default_layout: :simple}
      valid_config = %{base_config | grid: valid_grid}
      assert {:ok, _} = SimConfig.validate_config(valid_config)

      invalid_grid = %{width: 0, height: 5, default_layout: :simple}
      invalid_config = %{base_config | grid: invalid_grid}
      assert {:error, reasons} = SimConfig.validate_config(invalid_config)
      assert "Grid width must be a positive integer" in reasons
    end

    test "validates entity configuration" do
      base_config = SimConfig.get_config()
      
      valid_entity = %{spawn_interval: 5, id_length: 8}
      valid_config = %{base_config | entity: valid_entity}
      assert {:ok, _} = SimConfig.validate_config(valid_config)

      invalid_entity = %{spawn_interval: 0, id_length: 3}
      invalid_config = %{base_config | entity: invalid_entity}
      assert {:error, reasons} = SimConfig.validate_config(invalid_config)
      assert "Entity spawn_interval must be a positive integer" in reasons
    end

    test "validates tile configuration" do
      base_config = SimConfig.get_config()
      
      valid_tile = %{delay_default: 3, conveyor_transfer_immediate: false}
      valid_config = %{base_config | tile: valid_tile}
      assert {:ok, _} = SimConfig.validate_config(valid_config)

      invalid_tile = %{delay_default: -1, conveyor_transfer_immediate: "yes"}
      invalid_config = %{base_config | tile: invalid_tile}
      assert {:error, reasons} = SimConfig.validate_config(invalid_config)
      assert "Tile delay_default must be a positive integer" in reasons
    end
  end
end