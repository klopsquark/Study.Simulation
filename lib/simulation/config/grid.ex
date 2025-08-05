defmodule Simulation.Config.Grid do
  @moduledoc """
  Grid configuration module supporting multiple predefined layouts.
  Provides a flexible way to define different grid patterns for the simulation.
  """
  
  alias Simulation.Config.Simulation, as: SimConfig

  # Define layouts as functions instead of module attribute
  defp layouts do
    %{
      winding_path: %{
        name: "Winding Path",
        description: "A winding path from top-left to center with delays",
        tiles: &winding_path_tiles/0
      },
      simple_loop: %{
        name: "Simple Loop", 
        description: "A simple rectangular loop around the grid edges",
        tiles: &simple_loop_tiles/0
      },
      cross_pattern: %{
        name: "Cross Pattern",
        description: "A cross pattern with source at center and sinks at corners",
        tiles: &cross_pattern_tiles/0
      },
      straight_line: %{
        name: "Straight Line",
        description: "A simple straight line from left to right",
        tiles: &straight_line_tiles/0
      }
    }
  end

  @doc """
  Get all available layout names
  """
  def available_layouts do
    Map.keys(layouts())
  end

  @doc """
  Get layout information
  """
  def get_layout_info(layout_name) when is_atom(layout_name) do
    case Map.get(layouts(), layout_name) do
      nil -> {:error, "Unknown layout: #{layout_name}"}
      layout -> {:ok, Map.delete(layout, :tiles)}
    end
  end

  @doc """
  Get the tile configuration for a specific layout.
  Returns a list of tile specifications.
  """
  def get_layout(layout_name \\ nil) do
    layout_name = layout_name || SimConfig.get(:grid, :default_layout) || :winding_path
    
    case Map.get(layouts(), layout_name) do
      nil -> 
        {:error, "Unknown layout: #{layout_name}"}
      %{tiles: tile_fn} ->
        {:ok, tile_fn.()}
    end
  end

  @doc """
  Get the current grid dimensions from configuration
  """
  def grid_dimensions do
    config = SimConfig.grid_config()
    {config[:width], config[:height]}
  end

  @doc """
  Create a custom layout from a list of tile specifications
  """
  def create_custom_layout(tiles) when is_list(tiles) do
    if valid_tile_specs?(tiles) do
      {:ok, tiles}
    else
      {:error, "Invalid tile specifications"}
    end
  end

  # Layout definitions

  defp winding_path_tiles do
    [
      # Top row (left to right)
      %{x: 0, y: 0, type: :source, direction: :east},
      %{x: 1, y: 0, type: :conveyor, direction: :east},
      %{x: 2, y: 0, type: :conveyor, direction: :east},
      %{x: 3, y: 0, type: :conveyor, direction: :east},
      %{x: 4, y: 0, type: :conveyor, direction: :east},
      %{x: 5, y: 0, type: :conveyor, direction: :east},
      %{x: 6, y: 0, type: :conveyor, direction: :east},
      %{x: 7, y: 0, type: :conveyor, direction: :east},
      %{x: 8, y: 0, type: :conveyor, direction: :east},
      %{x: 9, y: 0, type: :conveyor, direction: :south},
      
      # Right column (going down)
      %{x: 9, y: 1, type: :conveyor, direction: :south},
      %{x: 9, y: 2, type: :conveyor, direction: :south},
      %{x: 9, y: 3, type: :delay, direction: :south, delay: 5},
      %{x: 9, y: 4, type: :conveyor, direction: :south},
      %{x: 9, y: 5, type: :conveyor, direction: :south},
      %{x: 9, y: 6, type: :conveyor, direction: :south},
      %{x: 9, y: 7, type: :conveyor, direction: :south},
      %{x: 9, y: 8, type: :conveyor, direction: :south},
      %{x: 9, y: 9, type: :conveyor, direction: :west},
      
      # Bottom row (right to left)
      %{x: 8, y: 9, type: :conveyor, direction: :west},
      %{x: 7, y: 9, type: :conveyor, direction: :west},
      %{x: 6, y: 9, type: :conveyor, direction: :west},
      %{x: 5, y: 9, type: :delay, direction: :west, delay: 3},
      %{x: 4, y: 9, type: :conveyor, direction: :west},
      %{x: 3, y: 9, type: :conveyor, direction: :west},
      %{x: 2, y: 9, type: :conveyor, direction: :west},
      %{x: 1, y: 9, type: :conveyor, direction: :west},
      %{x: 0, y: 9, type: :conveyor, direction: :north},
      
      # Left column (going up)
      %{x: 0, y: 8, type: :conveyor, direction: :north},
      %{x: 0, y: 7, type: :conveyor, direction: :north},
      %{x: 0, y: 6, type: :conveyor, direction: :north},
      %{x: 0, y: 5, type: :conveyor, direction: :north},
      %{x: 0, y: 4, type: :conveyor, direction: :north},
      %{x: 0, y: 3, type: :conveyor, direction: :north},
      %{x: 0, y: 2, type: :conveyor, direction: :north},
      %{x: 0, y: 1, type: :conveyor, direction: :east},
      
      # Inner path to sink
      %{x: 1, y: 1, type: :conveyor, direction: :east},
      %{x: 2, y: 1, type: :conveyor, direction: :east},
      %{x: 3, y: 1, type: :conveyor, direction: :south},
      %{x: 3, y: 2, type: :sink}
    ]
  end

  defp simple_loop_tiles do
    {width, height} = grid_dimensions()
    tiles = []
    
    # Top row
    tiles = tiles ++ for x <- 0..(width-2) do
      type = if x == 0, do: :source, else: :conveyor
      %{x: x, y: 0, type: type, direction: :east}
    end
    
    # Right column
    tiles = tiles ++ for y <- 0..(height-2) do
      %{x: width-1, y: y, type: :conveyor, direction: :south}
    end
    
    # Bottom row
    tiles = tiles ++ for x <- (width-1)..1//-1 do
      %{x: x, y: height-1, type: :conveyor, direction: :west}
    end
    
    # Left column (excluding corners)
    tiles = tiles ++ for y <- (height-1)..2//-1 do
      %{x: 0, y: y, type: :conveyor, direction: :north}
    end
    
    # Complete the loop
    tiles ++ [%{x: 0, y: 1, type: :sink}]
  end

  defp cross_pattern_tiles do
    {width, height} = grid_dimensions()
    center_x = div(width, 2)
    center_y = div(height, 2)
    
    tiles = [
      # Center source
      %{x: center_x, y: center_y, type: :source, direction: :omni},
      
      # Horizontal line
      %{x: center_x - 1, y: center_y, type: :conveyor, direction: :west},
      %{x: center_x + 1, y: center_y, type: :conveyor, direction: :east},
      
      # Vertical line
      %{x: center_x, y: center_y - 1, type: :conveyor, direction: :north},
      %{x: center_x, y: center_y + 1, type: :conveyor, direction: :south},
      
      # Corner sinks
      %{x: 0, y: 0, type: :sink},
      %{x: width - 1, y: 0, type: :sink},
      %{x: 0, y: height - 1, type: :sink},
      %{x: width - 1, y: height - 1, type: :sink}
    ]
    
    # Add paths to corners
    tiles ++ [
      # Path to top-left
      %{x: center_x - 2, y: center_y, type: :conveyor, direction: :west},
      %{x: center_x - 3, y: center_y, type: :conveyor, direction: :north},
      %{x: center_x - 3, y: center_y - 1, type: :conveyor, direction: :north},
      
      # Path to top-right
      %{x: center_x + 2, y: center_y, type: :conveyor, direction: :east},
      %{x: center_x + 3, y: center_y, type: :conveyor, direction: :north},
      %{x: center_x + 3, y: center_y - 1, type: :conveyor, direction: :north}
    ]
  end

  defp straight_line_tiles do
    {width, height} = grid_dimensions()
    y = div(height, 2)
    
    for x <- 0..(width-1) do
      cond do
        x == 0 -> %{x: x, y: y, type: :source, direction: :east}
        x == width - 1 -> %{x: x, y: y, type: :sink}
        rem(x, 3) == 0 -> %{x: x, y: y, type: :delay, direction: :east, delay: 2}
        true -> %{x: x, y: y, type: :conveyor, direction: :east}
      end
    end
  end

  # Validation

  defp valid_tile_specs?(tiles) do
    Enum.all?(tiles, &valid_tile_spec?/1)
  end

  defp valid_tile_spec?(%{x: x, y: y, type: type}) when is_integer(x) and is_integer(y) do
    type in [:source, :sink, :conveyor, :delay]
  end
  defp valid_tile_spec?(_), do: false
end