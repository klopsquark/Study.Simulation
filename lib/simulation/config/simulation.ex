defmodule Simulation.Config.Simulation do
  @moduledoc """
  Configuration module for simulation-specific settings.
  Centralizes all simulation parameters for easy management and runtime validation.
  """

  @default_config %{
    clock: %{
      tick_interval: 500,
      enabled: true
    },
    grid: %{
      width: 10,
      height: 10,
      default_layout: :winding_path
    },
    entity: %{
      spawn_interval: 3,
      id_length: 8
    },
    tile: %{
      delay_default: 5,
      conveyor_transfer_immediate: true
    },
    pubsub: %{
      topic: "simulation:updates"
    },
    registry: %{
      name: Simulation.Registry
    }
  }

  @doc """
  Get the complete simulation configuration.
  Merges application config with defaults.
  """
  def get_config do
    app_config = Application.get_env(:simulation, __MODULE__, %{})
    deep_merge(@default_config, app_config)
  end

  @doc """
  Get a specific configuration value by path.
  
  ## Examples
      
      iex> get(:clock, :tick_interval)
      500
      
      iex> get(:grid, :width)
      10
  """
  def get(path) when is_list(path) do
    get_in(get_config(), path)
  end
  
  def get(key) when is_atom(key) do
    Map.get(get_config(), key)
  end
  
  def get(key1, key2) do
    get_config()
    |> Map.get(key1, %{})
    |> Map.get(key2)
  end
  
  def get(key1, key2, key3) do
    get_config()
    |> Map.get(key1, %{})
    |> Map.get(key2, %{})
    |> Map.get(key3)
  end

  @doc """
  Get clock configuration
  """
  def clock_config, do: get(:clock)
  
  @doc """
  Get grid configuration
  """
  def grid_config, do: get(:grid)
  
  @doc """
  Get entity configuration
  """
  def entity_config, do: get(:entity)
  
  @doc """
  Get tile configuration
  """
  def tile_config, do: get(:tile)
  
  @doc """
  Get PubSub configuration
  """
  def pubsub_config, do: get(:pubsub)
  
  @doc """
  Get Registry configuration
  """
  def registry_config, do: get(:registry)

  @doc """
  Validate configuration at runtime.
  Returns {:ok, config} or {:error, reasons}
  """
  def validate_config(config \\ nil) do
    config = config || get_config()
    
    validations = [
      validate_clock(config[:clock]),
      validate_grid(config[:grid]),
      validate_entity(config[:entity]),
      validate_tile(config[:tile])
    ]
    
    errors = Enum.filter(validations, &match?({:error, _}, &1))
    
    if Enum.empty?(errors) do
      {:ok, config}
    else
      {:error, Enum.map(errors, fn {:error, reason} -> reason end)}
    end
  end

  # Private validation functions
  
  defp validate_clock(nil), do: {:error, "Clock configuration missing"}
  defp validate_clock(clock) do
    cond do
      !is_integer(clock[:tick_interval]) ->
        {:error, "Clock tick_interval must be an integer"}
      clock[:tick_interval] < 100 ->
        {:error, "Clock tick_interval must be at least 100ms"}
      !is_boolean(clock[:enabled]) ->
        {:error, "Clock enabled must be a boolean"}
      true ->
        :ok
    end
  end
  
  defp validate_grid(nil), do: {:error, "Grid configuration missing"}
  defp validate_grid(grid) do
    cond do
      !is_integer(grid[:width]) || grid[:width] < 1 ->
        {:error, "Grid width must be a positive integer"}
      !is_integer(grid[:height]) || grid[:height] < 1 ->
        {:error, "Grid height must be a positive integer"}
      !is_atom(grid[:default_layout]) ->
        {:error, "Grid default_layout must be an atom"}
      true ->
        :ok
    end
  end
  
  defp validate_entity(nil), do: {:error, "Entity configuration missing"}
  defp validate_entity(entity) do
    cond do
      !is_integer(entity[:spawn_interval]) || entity[:spawn_interval] < 1 ->
        {:error, "Entity spawn_interval must be a positive integer"}
      !is_integer(entity[:id_length]) || entity[:id_length] < 4 ->
        {:error, "Entity id_length must be at least 4"}
      true ->
        :ok
    end
  end
  
  defp validate_tile(nil), do: {:error, "Tile configuration missing"}
  defp validate_tile(tile) do
    cond do
      !is_integer(tile[:delay_default]) || tile[:delay_default] < 1 ->
        {:error, "Tile delay_default must be a positive integer"}
      !is_boolean(tile[:conveyor_transfer_immediate]) ->
        {:error, "Tile conveyor_transfer_immediate must be a boolean"}
      true ->
        :ok
    end
  end

  # Deep merge helper
  defp deep_merge(map1, map2) do
    Map.merge(map1, map2, fn
      _key, v1, v2 when is_map(v1) and is_map(v2) ->
        deep_merge(v1, v2)
      _key, _v1, v2 ->
        v2
    end)
  end
end