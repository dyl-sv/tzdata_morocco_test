defmodule TzdataMoroccoTest do
  @moduledoc """
  Helpers for checking `:tzdata` against the IANA Morocco rules.

  The test suite is the subject here; this module just holds what it needs.
  """

  @database Tzdata.TimeZoneDatabase

  @doc """
  Returns the offsets `:tzdata` reports for `zone` at the given UTC instant.

  Only `:total_offset` is comparable across tz implementations. The
  `:utc_offset` / `:std_offset` split is how one implementation chose to model
  that total as "standard time plus a DST saving", and they legitimately
  disagree: for Morocco pre-2026, `zic` calls a total of +01 "standard +00 with
  a +01 saving" while `:tzdata` calls it "standard +01 with no saving".

      iex> TzdataMoroccoTest.offsets_at("Africa/Casablanca", ~U[2027-06-01 12:00:00Z])
      %{utc_offset: 0, std_offset: 0, total_offset: 0}

  """
  @spec offsets_at(Calendar.time_zone(), DateTime.t()) ::
          %{utc_offset: integer(), std_offset: integer(), total_offset: integer()}
  def offsets_at(zone, %DateTime{} = utc_datetime) do
    {:ok, dt} = DateTime.shift_zone(utc_datetime, zone, @database)

    %{
      utc_offset: dt.utc_offset,
      std_offset: dt.std_offset,
      total_offset: dt.utc_offset + dt.std_offset
    }
  end

  @doc "Resolves a wall-clock `NaiveDateTime` in `zone`."
  @spec resolve_wall_clock(Calendar.time_zone(), NaiveDateTime.t()) :: tuple()
  def resolve_wall_clock(zone, %NaiveDateTime{} = naive) do
    DateTime.from_naive(naive, zone, @database)
  end

  @doc """
  Blocks until `:tzdata` has loaded IANA release `minimum` or newer.

  With `:autoupdate` enabled the newer release is downloaded and swapped in a few
  seconds *after* boot, so a suite that starts asserting immediately reads the
  release bundled in the hex package instead.
  """
  @spec await_release!(String.t(), timeout()) :: String.t()
  def await_release!(minimum, timeout_ms \\ 60_000) do
    deadline = System.monotonic_time(:millisecond) + timeout_ms
    do_await_release!(minimum, deadline)
  end

  defp do_await_release!(minimum, deadline) do
    loaded = Tzdata.tzdata_version()

    cond do
      # Release names are `<4-digit year><letter>`, so they sort chronologically.
      loaded >= minimum ->
        loaded

      System.monotonic_time(:millisecond) < deadline ->
        Process.sleep(250)
        do_await_release!(minimum, deadline)

      true ->
        raise """
        :tzdata has IANA release #{loaded} loaded, but this suite needs #{minimum} or newer.

        #{minimum} is the release that contains the Morocco change under test.
        :tzdata #{Application.spec(:tzdata, :vsn)} bundles an older one and upgrades
        itself over the network, so this usually means the download did not happen.

          * offline, or IANA unreachable? use the vendored copy instead:
                mix tzdata.build && TZDATA_PINNED=1 mix test

          * autoupdate turned off? see config/config.exs
        """
    end
  end
end
