defmodule Simulation.Config.GridTest do
  use ExUnit.Case, async: true
  
  alias Simulation.Config.Grid

  describe "available_layouts/0" do
    test "returns list of available layout names" do
      layouts = Grid.available_layouts()
      
      assert is_list(layouts)
      assert :winding_path in layouts
      assert :simple_loop in layouts
      assert :cross_pattern in layouts
      assert :straight_line in layouts
    end
  end

  describe "get_layout_info/1" do
    test "returns layout info for valid layout" do
      assert {:ok, info} = Grid.get_layout_info(:winding_path)
      assert info[:name] == "Winding Path"
      assert is_binary(info[:description])
    end

    test "returns error for invalid layout" do
      assert {:error, "Unknown layout: invalid_layout"} = Grid.get_layout_info(:invalid_layout)
    end
  end

  describe "get_layout/1" do
    test "returns winding path layout by default" do
      assert {:ok, tiles} = Grid.get_layout()
      assert is_list(tiles)
      assert length(tiles) > 0
      
      # Check first tile is source
      first_tile = List.first(tiles)
      assert first_tile[:type] == :source
      assert first_tile[:x] == 0
      assert first_tile[:y] == 0
    end

    test "returns specific layout when requested" do
      assert {:ok, tiles} = Grid.get_layout(:straight_line)
      assert is_list(tiles)
      
      # Check it's a straight line
      y_values = Enum.map(tiles, & &1[:y]) |> Enum.uniq()
      assert length(y_values) == 1
    end

    test "returns error for unknown layout" do
      assert {:error, "Unknown layout: unknown"} = Grid.get_layout(:unknown)
    end
  end

  describe "grid_dimensions/0" do
    test "returns grid dimensions from config" do
      {width, height} = Grid.grid_dimensions()
      assert width == 10
      assert height == 10
    end
  end

  describe "create_custom_layout/1" do
    test "accepts valid tile specifications" do
      tiles = [
        %{x: 0, y: 0, type: :source},
        %{x: 1, y: 0, type: :conveyor},
        %{x: 2, y: 0, type: :sink}
      ]
      
      assert {:ok, ^tiles} = Grid.create_custom_layout(tiles)
    end

    test "rejects invalid tile specifications" do
      invalid_tiles = [
        %{x: 0, y: 0, type: :invalid_type},
        %{x: 1, y: 0}
      ]
      
      assert {:error, "Invalid tile specifications"} = Grid.create_custom_layout(invalid_tiles)
    end
  end

  describe "layout definitions" do
    test "winding path layout has expected structure" do
      assert {:ok, tiles} = Grid.get_layout(:winding_path)
      
      # Should have source and sink
      sources = Enum.filter(tiles, & &1[:type] == :source)
      sinks = Enum.filter(tiles, & &1[:type] == :sink)
      delays = Enum.filter(tiles, & &1[:type] == :delay)
      
      assert length(sources) == 1
      assert length(sinks) == 1
      assert length(delays) > 0
      
      # Check source position
      [source] = sources
      assert source[:x] == 0
      assert source[:y] == 0
      
      # Check sink position
      [sink] = sinks
      assert sink[:x] == 3
      assert sink[:y] == 2
    end

    test "simple loop layout forms a loop" do
      assert {:ok, tiles} = Grid.get_layout(:simple_loop)
      
      # Should have exactly one source and one sink
      sources = Enum.filter(tiles, & &1[:type] == :source)
      sinks = Enum.filter(tiles, & &1[:type] == :sink)
      
      assert length(sources) == 1
      assert length(sinks) == 1
    end

    test "all tiles have required fields" do
      layouts = [:winding_path, :simple_loop, :cross_pattern, :straight_line]
      
      Enum.each(layouts, fn layout ->
        assert {:ok, tiles} = Grid.get_layout(layout)
        
        Enum.each(tiles, fn tile ->
          assert is_integer(tile[:x])
          assert is_integer(tile[:y])
          assert tile[:type] in [:source, :sink, :conveyor, :delay]
          
          # Non-sink tiles should have direction
          if tile[:type] != :sink do
            assert tile[:direction] in [:north, :south, :east, :west, :omni]
          end
          
          # Delay tiles should have delay value
          if tile[:type] == :delay do
            assert is_integer(tile[:delay])
            assert tile[:delay] > 0
          end
        end)
      end)
    end
  end
end