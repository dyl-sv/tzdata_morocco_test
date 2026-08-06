# Fail here, with instructions, rather than letting a stale database turn into a
# wall of unexplained one-hour offset mismatches.
TzdataMoroccoTest.await_release!("2026c")

IO.puts("""

  :tzdata      #{Application.spec(:tzdata, :vsn)}
  IANA release #{Tzdata.tzdata_version()}#{if System.get_env("TZDATA_PINNED") == "1", do: " (pinned, from priv/iana)", else: " (autoupdated from IANA)"}
""")

ExUnit.start()
