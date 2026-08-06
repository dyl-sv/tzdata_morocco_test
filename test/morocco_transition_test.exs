defmodule MoroccoTransitionTest do
  @moduledoc """
  Checks `:tzdata` against IANA 2026c for the two Moroccan zones.

      2026-02-15T02:00Z  +01 -> +00   Ramadan 2026 begins (negative DST)
      2026-03-22T02:00Z  +00 -> +01   Ramadan 2026 ends
      2026-09-20T01:00Z  +01 -> +00   the permanent shift, then +00 forever

  Losing the middle segment — Morocco is back at +01 for the ~6 months between
  the end of Ramadan 2026 and the shift — is the failure this suite catches.
  README.md has the zone lines this timeline comes from.
  """

  use ExUnit.Case, async: true

  doctest TzdataMoroccoTest

  @zones ["Africa/Casablanca", "Africa/El_Aaiun"]

  # 01:00Z, not 02:00Z: the zone line's UNTIL of `2026 Sep 20 2:00` is
  # unsuffixed, so it is wall clock in the zone's then-current +01.
  @shift_instant "2026-09-20T01:00:00Z"

  # Expected values are transcribed from the `zdump` output in
  # priv/reference/zdump-2026c-morocco.txt, not from :tzdata itself.
  @reference [
    {"2025-03-01T12:00:00Z", 0, "Ramadan 2025 is +00"},
    {"2025-06-01T12:00:00Z", 3600, "outside Ramadan 2025 is +01"},
    {"2026-02-15T01:59:59Z", 3600, "the second before Ramadan 2026 begins is +01"},
    {"2026-02-15T02:00:00Z", 0, "Ramadan 2026 begins at +00"},
    {"2026-03-22T01:59:59Z", 0, "the second before Ramadan 2026 ends is +00"},
    {"2026-03-22T02:00:00Z", 3600, "Ramadan 2026 ends back at +01"},
    {"2026-06-01T12:00:00Z", 3600, "the summer before the shift is +01"},
    {"2026-09-20T00:59:59Z", 3600, "the second before the shift is +01"},
    {@shift_instant, 0, "the shift instant is +00"},
    {"2026-10-01T12:00:00Z", 0, "the month after the shift is +00"},
    {"2027-03-01T12:00:00Z", 0, "Ramadan 2027 is +00, with no transition into it"},
    {"2027-06-01T12:00:00Z", 0, "the summer after the shift is +00, not +01"},
    {"2040-06-01T12:00:00Z", 0, "the far future is +00"}
  ]

  for zone <- @zones do
    describe "#{zone}" do
      for {instant, expected, description} <- @reference do
        test "#{description}" do
          assert_total_offset(unquote(zone), unquote(instant), unquote(expected))
        end
      end

      test "after the shift the offset is plain standard time, not negative DST" do
        # Distinguishes "the rules stopped" from "we are inside a Ramadan
        # window", which pre-2026 also totals +00 but as +01 saving -01:00.
        offsets = TzdataMoroccoTest.offsets_at(unquote(zone), utc!(@shift_instant))

        assert %{utc_offset: 0, std_offset: 0} = offsets
      end

      test "the shift makes the local hour 01:00-01:59 on 2026-09-20 ambiguous" do
        zone = unquote(zone)
        local = ~N[2026-09-20 01:30:00]

        case TzdataMoroccoTest.resolve_wall_clock(zone, local) do
          {:ambiguous, first, second} ->
            assert first.utc_offset + first.std_offset == 3600
            assert second.utc_offset + second.std_offset == 0

          {:ok, resolved} ->
            flunk("""
            Expected #{local} in #{zone} to be ambiguous, because the shift at \
            #{@shift_instant} moves clocks back an hour onto that local time.

            :tzdata resolved it unambiguously to #{DateTime.to_iso8601(resolved)}, \
            which means it has no transition there at all.
            """)

          other ->
            flunk("Expected #{local} in #{zone} to be ambiguous, got: #{inspect(other)}")
        end
      end
    end
  end

  defp assert_total_offset(zone, instant, expected) do
    %{total_offset: actual} = TzdataMoroccoTest.offsets_at(zone, utc!(instant))

    assert actual == expected, """
    #{zone} at #{instant} has the wrong UTC offset.

      expected #{format_offset(expected)}  (IANA #{Tzdata.tzdata_version()} via zdump)
      actual   #{format_offset(actual)}  (:tzdata #{Application.spec(:tzdata, :vsn)})
      out by   #{div(actual - expected, 60)} minutes

    Reference: priv/reference/zdump-2026c-morocco.txt
    """
  end

  defp utc!(instant) do
    {:ok, utc, 0} = DateTime.from_iso8601(instant)
    utc
  end

  defp format_offset(seconds) do
    sign = if seconds < 0, do: "-", else: "+"
    abs = abs(seconds)

    "#{sign}#{pad(div(abs, 3600))}:#{pad(abs |> rem(3600) |> div(60))}"
  end

  defp pad(n), do: n |> Integer.to_string() |> String.pad_leading(2, "0")
end
