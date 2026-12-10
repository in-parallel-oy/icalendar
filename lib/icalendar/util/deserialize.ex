defmodule ICalendar.Util.Deserialize do
  @moduledoc """
  Deserialize ICalendar Strings into Event structs.
  """

  alias ICalendar.Event
  alias ICalendar.Alarm
  alias ICalendar.Property

  def build_event(lines) when is_list(lines) do
    filtered_lines = Enum.filter(lines, &(&1 != ""))
    {event_lines, alarm_blocks} = extract_alarm_blocks(filtered_lines)

    alarms = Enum.map(alarm_blocks, &build_alarm/1)

    event_lines
    |> Enum.map(&retrieve_kvs/1)
    |> Enum.reduce(%Event{}, &parse_attr/2)
    |> Map.put(:alarms, alarms)
  end

  defp extract_alarm_blocks(lines) do
    extract_alarm_blocks(lines, [], [], nil)
  end

  defp extract_alarm_blocks([], event_lines, alarm_blocks, nil) do
    {Enum.reverse(event_lines), Enum.reverse(alarm_blocks)}
  end

  # Handle unclosed VALARM - discard incomplete alarm on malformed input
  defp extract_alarm_blocks([], event_lines, alarm_blocks, _current_alarm) do
    {Enum.reverse(event_lines), Enum.reverse(alarm_blocks)}
  end

  defp extract_alarm_blocks([head | tail], event_lines, alarm_blocks, current_alarm) do
    case {head, current_alarm} do
      {"BEGIN:VALARM", nil} ->
        extract_alarm_blocks(tail, event_lines, alarm_blocks, [])

      {"END:VALARM", alarm_lines} when is_list(alarm_lines) ->
        extract_alarm_blocks(tail, event_lines, [Enum.reverse(alarm_lines) | alarm_blocks], nil)

      {line, alarm_lines} when is_list(alarm_lines) ->
        extract_alarm_blocks(tail, event_lines, alarm_blocks, [line | alarm_lines])

      {line, nil} ->
        extract_alarm_blocks(tail, [line | event_lines], alarm_blocks, nil)
    end
  end

  defp build_alarm(lines) when is_list(lines) do
    alarm =
      lines
      |> Enum.filter(&(&1 != ""))
      |> Enum.map(&retrieve_kvs/1)
      |> Enum.reduce(%Alarm{}, &parse_alarm_attr/2)

    %{alarm | attendees: Enum.reverse(alarm.attendees)}
  end

  # Only the actions defined by RFC 5545 become atoms. Anything else (x-names,
  # IANA tokens, garbage) is kept as a string so that untrusted input can never
  # create new atoms.
  defp parse_alarm_attr(%Property{key: "ACTION", value: action}, acc) do
    %{acc | action: parse_alarm_action(action)}
  end

  defp parse_alarm_attr(%Property{key: "TRIGGER", value: trigger, params: params}, acc) do
    %{acc | trigger: parse_trigger(trigger, params)}
  end

  defp parse_alarm_attr(%Property{key: "DESCRIPTION", value: description}, acc) do
    %{acc | description: desanitized(description)}
  end

  defp parse_alarm_attr(%Property{key: "SUMMARY", value: summary}, acc) do
    %{acc | summary: desanitized(summary)}
  end

  defp parse_alarm_attr(%Property{key: "ATTENDEE", value: attendee}, acc) do
    %{acc | attendees: [attendee | acc.attendees]}
  end

  defp parse_alarm_attr(%Property{key: "REPEAT", value: repeat}, acc) do
    %{acc | repeat: String.to_integer(repeat)}
  end

  defp parse_alarm_attr(%Property{key: "DURATION", value: duration}, acc) do
    %{acc | duration: parse_duration(duration)}
  end

  defp parse_alarm_attr(_, acc), do: acc

  defp parse_alarm_action(action) do
    case String.downcase(action) do
      "audio" -> :audio
      "display" -> :display
      "email" -> :email
      _other -> action
    end
  end

  defp parse_trigger(trigger, %{"VALUE" => "DATE-TIME"} = params) do
    case to_date(trigger, Map.delete(params, "VALUE")) do
      {:ok, datetime} -> %{type: :datetime, value: datetime}
      {:error, _} -> nil
    end
  end

  defp parse_trigger(trigger, params) do
    seconds = parse_duration(trigger)
    related = if params["RELATED"] == "END", do: :end, else: :start
    %{type: :duration, value: seconds, related: related}
  end

  defp parse_duration(str) do
    {negative, duration_str} =
      case str do
        "-" <> rest -> {true, rest}
        "+" <> rest -> {false, rest}
        other -> {false, other}
      end

    case Timex.Duration.parse(duration_str) do
      {:ok, duration} ->
        seconds = Timex.Duration.to_seconds(duration, truncate: true)
        if negative, do: -seconds, else: seconds

      {:error, _} ->
        nil
    end
  end

  @doc ~S"""
  This function extracts the key and value parts from each line of a iCalendar
  string.

      iex> ICalendar.Util.Deserialize.retrieve_kvs("lorem:ipsum")
      %ICalendar.Property{key: "LOREM", params: %{}, value: "ipsum"}

  """
  def retrieve_kvs(line) do
    # Split Line up into key and value
    {key, value, params} =
      case String.split(line, ":", parts: 2, trim: true) do
        [key, value] ->
          [key, params] = retrieve_params(key)
          {key, value, params}

        [key] ->
          {key, nil, %{}}
      end

    %Property{key: String.upcase(key), value: value, params: params}
  end

  @doc ~S"""
  This function extracts parameter data from a key in an iCalendar string.

      iex> ICalendar.Util.Deserialize.retrieve_params(
      ...>   "DTSTART;TZID=America/Chicago")
      ["DTSTART", %{"TZID" => "America/Chicago"}]

  It should be able to handle multiple parameters per key:

      iex> ICalendar.Util.Deserialize.retrieve_params(
      ...>   "KEY;LOREM=ipsum;DOLOR=sit")
      ["KEY", %{"LOREM" => "ipsum", "DOLOR" => "sit"}]

  """
  def retrieve_params(key) do
    [key | params] = String.split(key, ";", trim: true)

    params =
      params
      |> Enum.reduce(%{}, fn param, acc ->
        case String.split(param, "=", parts: 2, trim: true) do
          [key, val] -> Map.merge(acc, %{key => val})
          [key] -> Map.merge(acc, %{key => nil})
          _ -> acc
        end
      end)

    [key, params]
  end

  def parse_attr(%Property{key: _, value: nil}, acc), do: acc

  def parse_attr(
        %Property{key: "DESCRIPTION", value: description},
        acc
      ) do
    %{acc | description: desanitized(description)}
  end

  def parse_attr(
        %Property{key: "DTSTART", value: dtstart, params: params},
        acc
      ) do
    {:ok, timestamp} = to_date(dtstart, params)
    %{acc | dtstart: timestamp}
  end

  def parse_attr(
        %Property{key: "DTEND", value: dtend, params: params},
        acc
      ) do
    {:ok, timestamp} = to_date(dtend, params)
    %{acc | dtend: timestamp}
  end

  def parse_attr(
        %Property{key: "DTSTAMP", value: dtstamp, params: params},
        acc
      ) do
    {:ok, timestamp} = to_date(dtstamp, params)
    %{acc | dtstamp: timestamp}
  end

  def parse_attr(
        %Property{key: "RRULE", value: rrule},
        acc
      ) do
    # Value will have the format FREQ=MONTHLY;BYDAY=MO,TU,WE,TH,FR;BYSETPOS=-1
    # Defined here: https://icalendar.org/iCalendar-RFC-5545/3-3-10-recurrence-rule.html

    rrule = parse_rrule(rrule)

    %{acc | rrule: rrule}
  end

  def parse_attr(
        %Property{key: "EXDATE", value: exdate, params: params},
        acc
      ) do
    # A single EXDATE property may hold several comma separated dates
    # (RFC 5545 Section 3.8.5.1), all sharing the property's parameters.
    exdates =
      exdate
      |> String.split(",", trim: true)
      |> Enum.reduce(Map.get(acc, :exdates, []), fn date, exdates ->
        {:ok, timestamp} = to_date(String.trim(date), params)
        [timestamp | exdates]
      end)

    %{acc | exdates: exdates}
  end

  def parse_attr(
        %Property{key: "RECURRENCE-ID", value: recurrence_id, params: params},
        acc
      ) do
    {:ok, timestamp} = to_date(recurrence_id, params)
    %{acc | recurrence_id: timestamp}
  end

  def parse_attr(
        %Property{key: "SUMMARY", value: summary},
        acc
      ) do
    %{acc | summary: desanitized(summary)}
  end

  def parse_attr(
        %Property{key: "LOCATION", value: location},
        acc
      ) do
    %{acc | location: desanitized(location)}
  end

  def parse_attr(
        %Property{key: "COMMENT", value: comment},
        acc
      ) do
    %{acc | comment: desanitized(comment)}
  end

  def parse_attr(
        %Property{key: "STATUS", value: status},
        acc
      ) do
    %{acc | status: status |> desanitized() |> String.downcase()}
  end

  def parse_attr(
        %Property{key: "CATEGORIES", value: categories},
        acc
      ) do
    %{acc | categories: String.split(desanitized(categories), ",")}
  end

  def parse_attr(
        %Property{key: "CLASS", value: class},
        acc
      ) do
    %{acc | class: class |> desanitized() |> String.downcase()}
  end

  def parse_attr(
        %Property{key: "GEO", value: geo},
        acc
      ) do
    %{acc | geo: to_geo(geo)}
  end

  def parse_attr(
        %Property{key: "UID", value: uid},
        acc
      ) do
    %{acc | uid: uid}
  end

  def parse_attr(
        %Property{key: "LAST-MODIFIED", value: modified},
        acc
      ) do
    {:ok, timestamp} = to_date(modified)
    %{acc | modified: timestamp}
  end

  def parse_attr(
        %Property{key: "ORGANIZER", params: _params, value: organizer},
        acc
      ) do
    %{acc | organizer: organizer}
  end

  def parse_attr(
        %Property{key: "ATTENDEE", params: params, value: value},
        acc
      ) do
    %{acc | attendees: [Map.put(params, :original_value, value)] ++ acc.attendees}
  end

  def parse_attr(
        %Property{key: "SEQUENCE", value: sequence},
        acc
      ) do
    %{acc | sequence: sequence}
  end

  def parse_attr(
        %Property{key: "URL", value: url},
        acc
      ) do
    %{acc | url: url |> desanitized()}
  end

  def parse_attr(_, acc), do: acc

  @doc ~S"""
  This function is designed to parse iCal datetime strings into erlang dates.

  It should be able to handle dates from the past:

      iex> {:ok, date} = ICalendar.Util.Deserialize.to_date("19930407T153022Z")
      ...> Timex.to_erl(date)
      {{1993, 4, 7}, {15, 30, 22}}

  As well as the future:

      iex> {:ok, date} = ICalendar.Util.Deserialize.to_date("39930407T153022Z")
      ...> Timex.to_erl(date)
      {{3993, 4, 7}, {15, 30, 22}}

  And should return error for incorrect dates:

      iex> ICalendar.Util.Deserialize.to_date("1993/04/07")
      {:error, "Expected `2 digit month` at line 1, column 5."}

  It should handle timezones from  the Olson Database:

      iex> {:ok, date} = ICalendar.Util.Deserialize.to_date("19980119T020000",
      ...> %{"TZID" => "America/Chicago"})
      ...> [Timex.to_erl(date), date.time_zone]
      [{{1998, 1, 19}, {2, 0, 0}}, "America/Chicago"]
  """
  def to_date(date_string, %{"TZID" => timezone}) do
    # Microsoft Outlook calendar .ICS files report times in Greenwich Standard Time (UTC +0)
    # so just convert this to UTC
    timezone =
      if Regex.match?(~r/\//, timezone) do
        timezone
      else
        Timex.Timezone.Utils.to_olson(timezone)
      end

    date_string =
      case String.last(date_string) do
        "Z" -> date_string
        _ -> date_string <> "Z"
      end

    Timex.parse(date_string <> timezone, "{YYYY}{0M}{0D}T{h24}{m}{s}Z{Zname}")
  end

  def to_date(date_string, %{"VALUE" => "DATE"}) do
    to_date(date_string <> "T000000Z")
  end

  def to_date(date_string, %{}) do
    to_date(date_string, %{"TZID" => "Etc/UTC"})
  end

  def to_date(date_string) do
    to_date(date_string, %{"TZID" => "Etc/UTC"})
  end

  defp to_geo(geo) do
    geo
    |> desanitized()
    |> String.split(";")
    |> Enum.map(fn x -> Float.parse(x) end)
    |> Enum.map(fn {x, _} -> x end)
    |> List.to_tuple()
  end

  @doc ~S"""

  This function should strip any sanitization that has been applied to content
  within an iCal string.

      iex> ICalendar.Util.Deserialize.desanitized(~s(lorem\\, ipsum))
      "lorem, ipsum"
  """
  def desanitized(string) do
    string
    |> String.replace(~s(\\), "")
  end

  @doc """
  This function builds an rrule struct.

  RRULE:FREQ=WEEKLY;WKST=SU;UNTIL=20201204T045959Z;INTERVAL=2;BYDAY=TH,WE;BYSETPOS=-1

  will get turned into:

  ```elixir
  %{
    byday: ["TH", "WE"],
    freq: "WEEKLY",
    bysetpos: [-1],
    interval: 2,
    until: ~U[2020-12-04 04:59:59Z]
  }
  ```
  """
  def parse_rrule(rrule) do
    rrule
    |> String.split(";")
    |> Enum.reduce(%{}, fn rule, hash ->
      [key, value] = rule |> String.split("=")

      case key |> String.downcase() |> String.to_existing_atom() do
        :freq ->
          hash |> Map.put(:freq, value)

        :until ->
          hash |> Map.put(:until, ICalendar.Util.DateParser.parse(value))

        :count ->
          hash |> Map.put(:count, String.to_integer(value))

        :interval ->
          hash |> Map.put(:interval, String.to_integer(value))

        :bysecond ->
          hash |> Map.put(:bysecond, String.split(value, ","))

        :byminute ->
          hash |> Map.put(:byminute, String.split(value, ","))

        :byhour ->
          hash |> Map.put(:byhour, String.split(value, ","))

        :byday ->
          hash |> Map.put(:byday, String.split(value, ","))

        :bymonthday ->
          hash |> Map.put(:bymonthday, String.split(value, ","))

        :byyearday ->
          hash |> Map.put(:byyearday, String.split(value, ","))

        :byweekno ->
          hash |> Map.put(:byweekno, String.split(value, ","))

        :bymonth ->
          hash |> Map.put(:bymonth, String.split(value, ","))

        :bysetpos ->
          hash |> Map.put(:bysetpos, Enum.map(String.split(value, ","), &String.to_integer(&1)))

        :wkst ->
          hash |> Map.put(:wkst, value)

        _ ->
          hash
      end
    end)
  end
end
