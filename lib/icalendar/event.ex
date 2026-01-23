defmodule ICalendar.Event do
  @moduledoc """
  Calendars have events.
  """

  defstruct summary: nil,
            dtstart: nil,
            dtend: nil,
            rrule: nil,
            exdates: [],
            recurrence_id: nil,
            dtstamp: nil,
            description: nil,
            location: nil,
            url: nil,
            uid: nil,
            prodid: nil,
            status: nil,
            categories: nil,
            class: nil,
            comment: nil,
            geo: nil,
            modified: nil,
            organizer: nil,
            sequence: nil,
            attendees: [],
            alarms: []
end

defimpl ICalendar.Serialize, for: ICalendar.Event do
  alias ICalendar.Util.KV

  def to_ics(event, _options \\ []) do
    {alarms, fields} = event |> Map.from_struct() |> Map.pop(:alarms, [])
    contents = to_kvs(fields)
    alarms_ics = serialize_alarms(alarms)

    """
    BEGIN:VEVENT
    #{contents}#{alarms_ics}END:VEVENT
    """
  end

  defp to_kvs(fields) do
    fields
    |> Enum.map(&to_kv/1)
    |> List.flatten()
    |> Enum.sort()
    |> Enum.join()
  end

  defp serialize_alarms([]), do: ""

  defp serialize_alarms(alarms) do
    alarms
    |> Enum.map(&ICalendar.Serialize.to_ics/1)
    |> Enum.join()
  end

  defp to_kv({:exdates, value}) when is_list(value) do
    case value do
      [] ->
        ""

      exdates ->
        exdates
        |> Enum.map(&KV.build("EXDATE", &1))
    end
  end

  defp to_kv({:recurrence_id, value}) do
    KV.build("RECURRENCE-ID", value)
  end

  defp to_kv({key, value}) do
    name = key |> to_string |> String.upcase()
    KV.build(name, value)
  end
end
