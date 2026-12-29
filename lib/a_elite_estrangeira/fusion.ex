defmodule AEliteEstrangeira.Fusion do
  @moduledoc false

  @capacity 2
  @order_cap 240
  @training_seconds_per_order 2000
  @powerups [
    %{level: 1, cost: 1, order_increment: 1},
    %{level: 2, cost: 2, order_increment: 2},
    %{level: 3, cost: 4, order_increment: 4},
    %{level: 4, cost: 8, order_increment: 8},
    %{level: 5, cost: 15, order_increment: 15},
    %{level: 6, cost: 20, order_increment: 20}
  ]
  @kinds ~w(cartridge game definition part resident station surface goal)
  @excluded_reasons ~w(fault engine chained worker listed training)

  def capacity, do: @capacity
  def order_cap, do: @order_cap
  def powerups, do: @powerups
  def kinds, do: @kinds
  def excluded_reasons, do: @excluded_reasons

  def powerup(level), do: Enum.find(@powerups, &(&1.level == level))

  def order_from_life(life) when is_integer(life) do
    min(@order_cap, max(1, div(life, 20)))
  end

  def tier(order) when order >= 220, do: 4
  def tier(order) when order >= 150, do: 3
  def tier(order) when order >= 75, do: 2
  def tier(_order), do: 1

  def training_seconds(target_order), do: @training_seconds_per_order * target_order

  def speedup_cost(remaining_seconds) when is_integer(remaining_seconds) do
    ceil(max(0, remaining_seconds) / 3600)
  end

  def eligible?(parent) do
    parent.kind in @kinds and is_nil(parent[:excluded_reason]) and
      parent[:excluded_reason] not in @excluded_reasons
  end

  def plan(first, second, powerup_level \\ 0) do
    powerup = powerup(powerup_level)

    cond do
      first.name == second.name ->
        {:error, :same_parent}

      powerup_level != 0 and is_nil(powerup) ->
        {:error, :unknown_powerup}

      not eligible?(first) ->
        {:error, {:excluded, first.name, first[:excluded_reason]}}

      not eligible?(second) ->
        {:error, {:excluded, second.name, second[:excluded_reason]}}

      true ->
        increment = if powerup, do: powerup.order_increment, else: 0
        cost = if powerup, do: powerup.cost, else: 0
        target_order = min(@order_cap, first.order + second.order + increment)

        {:ok,
         %{
           parents: [first.name, second.name],
           parent_kinds: [first.kind, second.kind],
           parent_orders: [first.order, second.order],
           capacity: @capacity,
           occupied: @capacity,
           target_order: target_order,
           tier: tier(target_order),
           training_seconds: training_seconds(target_order),
           powerup_level: powerup_level,
           powerup_cost: cost,
           order_increment: increment,
           steps: Enum.uniq((first[:steps] || []) ++ (second[:steps] || []))
         }}
    end
  end
end
