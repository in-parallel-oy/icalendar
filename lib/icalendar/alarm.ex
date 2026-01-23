defmodule ICalendar.Alarm do
  @moduledoc """
  Represents a VALARM component within an iCalendar event.

  Alarms are used to specify reminders for calendar events.
  """

  defstruct action: nil,
            trigger: nil,
            description: nil,
            summary: nil,
            attendees: [],
            repeat: nil,
            duration: nil
end

defimpl ICalendar.Serialize, for: ICalendar.Alarm do
  def to_ics(alarm, _options \\ []) do
    contents = to_kvs(alarm)

    """
    BEGIN:VALARM
    #{contents}END:VALARM
    """
  end

  defp to_kvs(alarm) do
    []
    |> add_action(alarm.action)
    |> add_trigger(alarm.trigger)
    |> maybe_add("DESCRIPTION", alarm.description)
    |> maybe_add("SUMMARY", alarm.summary)
    |> add_attendees(alarm.attendees)
    |> maybe_add("REPEAT", alarm.repeat)
    |> add_duration(alarm.duration)
    |> Enum.reverse()
    |> Enum.join()
  end

  defp add_action(acc, nil), do: acc

  defp add_action(acc, action) when is_atom(action) do
    ["ACTION:#{action |> Atom.to_string() |> String.upcase()}\n" | acc]
  end

  defp add_action(acc, action) when is_binary(action) do
    ["ACTION:#{String.upcase(action)}\n" | acc]
  end

  defp add_trigger(acc, nil), do: acc

  defp add_trigger(acc, %{type: :duration, value: seconds, related: related})
       when is_integer(seconds) do
    duration_str = seconds_to_duration(seconds)

    case related do
      :end -> ["TRIGGER;RELATED=END:#{duration_str}\n" | acc]
      _ -> ["TRIGGER:#{duration_str}\n" | acc]
    end
  end

  defp add_trigger(acc, %{type: :duration, value: seconds}) when is_integer(seconds) do
    duration_str = seconds_to_duration(seconds)
    ["TRIGGER:#{duration_str}\n" | acc]
  end

  defp add_trigger(acc, %{type: :datetime, value: datetime}) do
    formatted = ICalendar.Util.KV.build("TRIGGER;VALUE=DATE-TIME", datetime)
    [formatted | acc]
  end

  defp maybe_add(acc, _key, nil), do: acc
  defp maybe_add(acc, key, value), do: ["#{key}:#{value}\n" | acc]

  defp add_attendees(acc, []), do: acc

  defp add_attendees(acc, attendees) do
    attendee_lines =
      attendees
      |> Enum.map(fn attendee -> "ATTENDEE:#{attendee}\n" end)

    attendee_lines ++ acc
  end

  defp add_duration(acc, nil), do: acc

  defp add_duration(acc, seconds) when is_integer(seconds) do
    duration_str = seconds_to_duration(abs(seconds))
    ["DURATION:#{duration_str}\n" | acc]
  end

  defp seconds_to_duration(seconds) when is_integer(seconds) do
    {negative, abs_seconds} =
      if seconds < 0 do
        {true, -seconds}
      else
        {false, seconds}
      end

    prefix = if negative, do: "-", else: ""

    weeks = div(abs_seconds, 604_800)
    remaining = rem(abs_seconds, 604_800)
    days = div(remaining, 86_400)
    remaining = rem(remaining, 86_400)
    hours = div(remaining, 3_600)
    remaining = rem(remaining, 3_600)
    minutes = div(remaining, 60)
    secs = rem(remaining, 60)

    time_part =
      cond do
        hours > 0 or minutes > 0 or secs > 0 ->
          h = if hours > 0, do: "#{hours}H", else: ""
          m = if minutes > 0, do: "#{minutes}M", else: ""
          s = if secs > 0, do: "#{secs}S", else: ""
          "T#{h}#{m}#{s}"

        weeks == 0 and days == 0 ->
          "T0S"

        true ->
          ""
      end

    date_part =
      cond do
        weeks > 0 -> "#{weeks}W"
        days > 0 -> "#{days}D"
        true -> ""
      end

    "#{prefix}P#{date_part}#{time_part}"
  end
end
