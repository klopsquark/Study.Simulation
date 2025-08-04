defmodule SimulationWeb.GridLive do
  use SimulationWeb, :live_view
  alias Simulation.TileServer

  @impl true
  def mount(_params, _session, socket) do
    # Subscribe to events from the simulation
    if connected?(socket), do: Phoenix.PubSub.subscribe(Simulation.PubSub, "sim_events")

    # Get initial state
    grid_state = Simulation.get_grid_state()
    width =
      if grid_state == [] do
        1
      else
        grid_state |> Enum.map(fn %{id: {x, _}} -> x end) |> Enum.max() |> then(&(&1 + 1))
      end

    socket =
      assign(socket,
        grid: grid_state |> Map.new(&{&1.id, &1}),
        grid_width: width,
        step_count: 0
      )

    {:ok, socket}
  end

  @impl true
  def handle_info({:tick, step}, socket) do
    {:noreply, assign(socket, :step_count, step)}
  end

  def handle_info({:entity_spawned, %{id: id, entity: entity}}, socket) do
    grid = put_in(socket.assigns.grid, [id, :occupied_by], entity)
    {:noreply, assign(socket, :grid, grid)}
  end

  def handle_info({:entity_moved, %{from_id: from, to_id: to, entity: entity}}, socket) do
    grid =
      socket.assigns.grid
      |> put_in([from, :occupied_by], nil)
      |> put_in([to, :occupied_by], entity)

    {:noreply, assign(socket, :grid, grid)}
  end

  def handle_info({:entity_consumed, %{from_id: from, to_id: to, entity: _entity}}, socket) do
    grid =
      socket.assigns.grid
      |> put_in([from, :occupied_by], nil)
      |> put_in([to, :occupied_by], nil) # Sink is immediately free

    {:noreply, assign(socket, :grid, grid)}
  end

  @impl true
  def render(assigns) do
    ~H"""
    <div class="p-8 font-sans">
      <h1 class="text-3xl font-bold">Conveyor Simulation</h1>
      <p class="text-lg text-gray-600">Simulation Step: <span class="font-mono font-bold"><%= @step_count %></span></p>

      <div
        class="mt-6 grid border-2 border-gray-300"
        style={"grid-template-columns: repeat(#{assigns.grid_width}, minmax(0, 1fr));"}
      >
        <%= for {_, tile} <- @grid |> Enum.sort_by(fn {id, _} -> id end) do %>
          <.tile data={tile} />
        <% end %>
      </div>
    </div>
    """
  end

  defp tile(assigns) do
    ~H"""
    <div
      class={"h-28 w-28 flex flex-col items-center justify-center border border-gray-200 #{tile_color(@data.type)}"}
    >
      <div class="absolute top-1 left-1 text-xs font-mono text-gray-500">
        <%= inspect(@data.id) %>
      </div>
      <div :if={@data.occupied_by} class="flex items-center justify-center h-12 w-12 bg-white/50 rounded-full animate-pulse">
        <Heroicons.Solid.cube class="h-8 w-8 text-yellow-900" />
      </div>
      <div :if={!@data.occupied_by}>
        <%= tile_icon(@data) %>
      </div>
      <div class="absolute bottom-1 text-xs font-bold uppercase text-gray-600">
        <%= @data.type %>
      </div>
    </div>
    """
  end

  defp tile_color(:source), do: "bg-green-100"
  defp tile_color(:sink), do: "bg-gray-800"
  defp tile_color(:delay), do: "bg-blue-100"
  defp tile_color(:conveyor), do: "bg-gray-100"

  defp tile_icon(%{type: :source, config: %{direction: dir}}), do: direction_icon(dir)
  defp tile_icon(%{type: :delay, config: %{direction: dir}}), do: direction_icon(dir)
  defp tile_icon(%{type: :conveyor, config: %{direction: dir}}), do: direction_icon(dir)
  defp tile_icon(%{type: :sink}), do: ~H'<Heroicons.Solid.archive_box_x_mark class="h-10 w-10 text-white" />'
  defp tile_icon(_), do: ""

  defp direction_icon(:north), do: ~H'<Heroicons.Solid.arrow_up class="h-10 w-10 text-gray-400" />'
  defp direction_icon(:south), do: ~H'<Heroicons.Solid.arrow_down class="h-10 w-10 text-gray-400" />'
  defp direction_icon(:east), do: ~H'<Heroicons.Solid.arrow_right class="h-10 w-10 text-gray-400" />'
  defp direction_icon(:west), do: ~H'<Heroicons.Solid.arrow_left class="h-10 w-10 text-gray-400" />'
end
