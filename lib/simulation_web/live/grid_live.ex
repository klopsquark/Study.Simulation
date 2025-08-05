defmodule SimulationWeb.GridLive do
  use SimulationWeb, :live_view
  require Logger
  
  alias Simulation.Config.Simulation, as: SimConfig
  
  @impl true
  def mount(_params, _session, socket) do
    if connected?(socket) do
      # Subscribe to both simulation events and UI-specific batch updates
      pubsub_topic = SimConfig.get(:pubsub, :topic)
      Phoenix.PubSub.subscribe(Simulation.PubSub, pubsub_topic)
      Phoenix.PubSub.subscribe(Simulation.PubSub, "#{pubsub_topic}:ui")
    end
    
    # Get the initial grid state with debugging
    grid_state = Simulation.get_grid_state_alt()
    Logger.debug("Initial grid state: #{inspect(grid_state)}")
    
    {:ok, assign(socket, 
      grid_state: grid_state,
      step_count: 0,
      last_update: System.monotonic_time(:millisecond)
    )}
  end
  
  @impl true
  def handle_info({:tick, step}, socket) do
    # Just update step count on tick - batch state update will come separately
    {:noreply, assign(socket, step_count: step)}
  end
  
  @impl true
  def handle_info({:batch_state_update, grid_state, step}, socket) do
    # Efficient batch state update from cache
    current_time = System.monotonic_time(:millisecond)
    
    Logger.debug("LiveView: Received batch state update with #{map_size(grid_state)} tiles")
    
    {:noreply, assign(socket, 
      grid_state: grid_state,
      step_count: step,
      last_update: current_time
    )}
  end

  # Handle other simulation events for debugging
  @impl true
  def handle_info({:entity_spawned, payload}, socket) do
    Logger.debug("Entity spawned: #{inspect(payload)}")
    {:noreply, socket}
  end

  @impl true
  def handle_info({:entity_moved, payload}, socket) do
    Logger.debug("Entity moved: #{inspect(payload)}")
    {:noreply, socket}
  end

  @impl true
  def handle_info({:entity_consumed, payload}, socket) do
    Logger.debug("Entity consumed: #{inspect(payload)}")
    {:noreply, socket}
  end
  
  @impl true
  def render(assigns) do
    ~H"""
    <div class="container mx-auto p-4">
      <h1 class="text-2xl font-bold mb-4">Simulation Grid</h1>
      <div class="mb-4">Step Count: <%= @step_count %></div>
      <div class="mb-4">Grid State Keys: <%= inspect(Map.keys(@grid_state)) %></div>
      
      <div class="grid-container">
        <%= if map_size(@grid_state) > 0 do %>
          <%= for y <- 0..get_max_y(@grid_state) do %>
            <div class="flex">
              <%= for x <- 0..get_max_x(@grid_state) do %>
                <%= render_tile(@grid_state, {x, y}) %>
              <% end %>
            </div>
          <% end %>
        <% else %>
          <div class="text-red-500">No grid data available</div>
        <% end %>
      </div>
    </div>
    """
  end
  
  # Helper functions without using ~H sigil directly
  defp get_max_x(grid_state) do
    if map_size(grid_state) > 0 do
      grid_state
      |> Map.keys()
      |> Enum.map(fn {x, _y} -> x end)
      |> Enum.max()
    else
      9  # Default to 10x10 grid
    end
  end
  
  defp get_max_y(grid_state) do
    if map_size(grid_state) > 0 do
      grid_state
      |> Map.keys()
      |> Enum.map(fn {_x, y} -> y end)
      |> Enum.max()
    else
      9  # Default to 10x10 grid
    end
  end
  
  defp render_tile(grid_state, coords) do
    tile = Map.get(grid_state, coords)
    
    {tile_class, tile_label} = case tile do
      %{type: :source} -> {"bg-blue-500 text-white", "S"}
      %{type: :sink} -> {"bg-red-500 text-white", "K"}
      %{type: :conveyor} -> {"bg-green-300", "C"}
      %{type: :delay} -> {"bg-yellow-300", "D"}
      _ -> {"bg-gray-200", "?"}
    end
    
    entity_class = if tile && Map.get(tile, :occupied_by), do: "ring-4 ring-black", else: ""
    
    assigns = %{
      coords: coords,
      tile_class: tile_class,
      tile_label: tile_label,
      entity_class: entity_class,
      has_entity: tile && Map.get(tile, :occupied_by),
      tile: tile
    }
    
    ~H"""
    <div class={"w-12 h-12 border border-gray-400 #{@tile_class} #{@entity_class} flex flex-col items-center justify-center text-xs font-bold"}>
      <div class="text-xs"><%= @tile_label %></div>
      <%= if @has_entity do %>
        <div class="w-2 h-2 bg-black rounded-full"></div>
      <% end %>
    </div>
    """
  end
end