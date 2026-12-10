defmodule ICalendar.AlarmTest do
  use ExUnit.Case

  alias ICalendar.Alarm
  alias ICalendar.Event

  describe "alarm parsing" do
    test "parses DISPLAY alarm with duration trigger" do
      ics = """
      BEGIN:VCALENDAR
      BEGIN:VEVENT
      SUMMARY:Test Event
      DTSTART:20240115T100000Z
      DTEND:20240115T110000Z
      BEGIN:VALARM
      ACTION:DISPLAY
      TRIGGER:-PT10M
      DESCRIPTION:This is an event reminder
      END:VALARM
      END:VEVENT
      END:VCALENDAR
      """

      [event] = ICalendar.from_ics(ics)

      assert length(event.alarms) == 1
      [alarm] = event.alarms

      assert %Alarm{
               action: :display,
               description: "This is an event reminder",
               trigger: %{type: :duration, value: -600, related: :start}
             } = alarm
    end

    test "keeps unknown ACTION as a string without creating atoms" do
      action = "X-UNKNOWN-#{System.unique_integer([:positive])}"

      ics = """
      BEGIN:VCALENDAR
      BEGIN:VEVENT
      SUMMARY:Test Event
      DTSTART:20240115T100000Z
      BEGIN:VALARM
      ACTION:#{action}
      TRIGGER:-PT15M
      END:VALARM
      END:VEVENT
      END:VCALENDAR
      """

      [event] = ICalendar.from_ics(ics)
      [alarm] = event.alarms

      assert alarm.action == action
      assert_raise ArgumentError, fn -> String.to_existing_atom(String.downcase(action)) end
      assert ICalendar.Serialize.to_ics(alarm) =~ "ACTION:#{action}"
    end

    test "parses AUDIO alarm" do
      ics = """
      BEGIN:VCALENDAR
      BEGIN:VEVENT
      SUMMARY:Test Event
      DTSTART:20240115T100000Z
      BEGIN:VALARM
      ACTION:AUDIO
      TRIGGER:-PT15M
      END:VALARM
      END:VEVENT
      END:VCALENDAR
      """

      [event] = ICalendar.from_ics(ics)
      [alarm] = event.alarms

      assert %Alarm{
               action: :audio,
               trigger: %{type: :duration, value: -900, related: :start}
             } = alarm
    end

    test "parses EMAIL alarm with attendees" do
      ics = """
      BEGIN:VCALENDAR
      BEGIN:VEVENT
      SUMMARY:Test Event
      DTSTART:20240115T100000Z
      BEGIN:VALARM
      ACTION:EMAIL
      TRIGGER:-PT1H
      SUMMARY:Meeting reminder
      DESCRIPTION:Your meeting starts in 1 hour
      ATTENDEE:mailto:user@example.com
      END:VALARM
      END:VEVENT
      END:VCALENDAR
      """

      [event] = ICalendar.from_ics(ics)
      [alarm] = event.alarms

      assert %Alarm{
               action: :email,
               summary: "Meeting reminder",
               description: "Your meeting starts in 1 hour",
               attendees: ["mailto:user@example.com"],
               trigger: %{type: :duration, value: -3600, related: :start}
             } = alarm
    end

    test "parses alarm with RELATED=END trigger" do
      ics = """
      BEGIN:VCALENDAR
      BEGIN:VEVENT
      SUMMARY:Test Event
      DTSTART:20240115T100000Z
      BEGIN:VALARM
      ACTION:DISPLAY
      TRIGGER;RELATED=END:-PT5M
      DESCRIPTION:Event ending soon
      END:VALARM
      END:VEVENT
      END:VCALENDAR
      """

      [event] = ICalendar.from_ics(ics)
      [alarm] = event.alarms

      assert %Alarm{trigger: %{type: :duration, value: -300, related: :end}} = alarm
    end

    test "parses alarm with repeat and duration" do
      ics = """
      BEGIN:VCALENDAR
      BEGIN:VEVENT
      SUMMARY:Test Event
      DTSTART:20240115T100000Z
      BEGIN:VALARM
      ACTION:AUDIO
      TRIGGER:-PT30M
      REPEAT:3
      DURATION:PT5M
      END:VALARM
      END:VEVENT
      END:VCALENDAR
      """

      [event] = ICalendar.from_ics(ics)
      [alarm] = event.alarms

      assert %Alarm{repeat: 3, duration: 300} = alarm
    end

    test "parses multiple alarms" do
      ics = """
      BEGIN:VCALENDAR
      BEGIN:VEVENT
      SUMMARY:Test Event
      DTSTART:20240115T100000Z
      BEGIN:VALARM
      ACTION:DISPLAY
      TRIGGER:-PT10M
      DESCRIPTION:10 minute warning
      END:VALARM
      BEGIN:VALARM
      ACTION:DISPLAY
      TRIGGER:-PT5M
      DESCRIPTION:5 minute warning
      END:VALARM
      END:VEVENT
      END:VCALENDAR
      """

      [event] = ICalendar.from_ics(ics)

      assert length(event.alarms) == 2
      descriptions = Enum.map(event.alarms, & &1.description)
      assert "10 minute warning" in descriptions
      assert "5 minute warning" in descriptions
    end

    test "parses positive duration trigger" do
      ics = """
      BEGIN:VCALENDAR
      BEGIN:VEVENT
      SUMMARY:Test Event
      DTSTART:20240115T100000Z
      BEGIN:VALARM
      ACTION:DISPLAY
      TRIGGER;RELATED=END:PT5M
      DESCRIPTION:Post-event reminder
      END:VALARM
      END:VEVENT
      END:VCALENDAR
      """

      [event] = ICalendar.from_ics(ics)
      [alarm] = event.alarms

      assert %Alarm{trigger: %{type: :duration, value: 300, related: :end}} = alarm
    end

    test "parses duration with days" do
      ics = """
      BEGIN:VCALENDAR
      BEGIN:VEVENT
      SUMMARY:Test Event
      DTSTART:20240115T100000Z
      BEGIN:VALARM
      ACTION:DISPLAY
      TRIGGER:-P1D
      DESCRIPTION:1 day reminder
      END:VALARM
      END:VEVENT
      END:VCALENDAR
      """

      [event] = ICalendar.from_ics(ics)
      [alarm] = event.alarms

      assert %Alarm{trigger: %{type: :duration, value: -86400, related: :start}} = alarm
    end

    test "parses duration with weeks" do
      ics = """
      BEGIN:VCALENDAR
      BEGIN:VEVENT
      SUMMARY:Test Event
      DTSTART:20240115T100000Z
      BEGIN:VALARM
      ACTION:DISPLAY
      TRIGGER:-P1W
      DESCRIPTION:1 week reminder
      END:VALARM
      END:VEVENT
      END:VCALENDAR
      """

      [event] = ICalendar.from_ics(ics)
      [alarm] = event.alarms

      assert %Alarm{trigger: %{type: :duration, value: -604_800, related: :start}} = alarm
    end

    test "event without alarms has empty alarms list" do
      ics = """
      BEGIN:VCALENDAR
      BEGIN:VEVENT
      SUMMARY:Test Event
      DTSTART:20240115T100000Z
      END:VEVENT
      END:VCALENDAR
      """

      [event] = ICalendar.from_ics(ics)

      assert event.alarms == []
    end

    test "parses alarm with absolute datetime trigger" do
      ics = """
      BEGIN:VCALENDAR
      BEGIN:VEVENT
      SUMMARY:Test Event
      DTSTART:20240115T100000Z
      BEGIN:VALARM
      ACTION:DISPLAY
      TRIGGER;VALUE=DATE-TIME:20240115T093000Z
      DESCRIPTION:Absolute time reminder
      END:VALARM
      END:VEVENT
      END:VCALENDAR
      """

      [event] = ICalendar.from_ics(ics)
      [alarm] = event.alarms

      assert %Alarm{
               action: :display,
               description: "Absolute time reminder",
               trigger: %{type: :datetime, value: datetime}
             } = alarm

      assert datetime.year == 2024
      assert datetime.month == 1
      assert datetime.day == 15
      assert datetime.hour == 9
      assert datetime.minute == 30
    end

    test "parses multiple attendees in correct order" do
      ics = """
      BEGIN:VCALENDAR
      BEGIN:VEVENT
      SUMMARY:Test Event
      DTSTART:20240115T100000Z
      BEGIN:VALARM
      ACTION:EMAIL
      TRIGGER:-PT1H
      SUMMARY:Meeting reminder
      DESCRIPTION:Your meeting starts in 1 hour
      ATTENDEE:mailto:first@example.com
      ATTENDEE:mailto:second@example.com
      ATTENDEE:mailto:third@example.com
      END:VALARM
      END:VEVENT
      END:VCALENDAR
      """

      [event] = ICalendar.from_ics(ics)
      [alarm] = event.alarms

      assert alarm.attendees == [
               "mailto:first@example.com",
               "mailto:second@example.com",
               "mailto:third@example.com"
             ]
    end
  end

  describe "alarm serialization" do
    test "serializes DISPLAY alarm" do
      alarm = %Alarm{
        action: :display,
        trigger: %{type: :duration, value: -600, related: :start},
        description: "Event reminder"
      }

      ics = ICalendar.Serialize.to_ics(alarm)

      assert ics =~ "BEGIN:VALARM"
      assert ics =~ "ACTION:DISPLAY"
      assert ics =~ "TRIGGER:-PT10M"
      assert ics =~ "DESCRIPTION:Event reminder"
      assert ics =~ "END:VALARM"
    end

    test "serializes alarm with RELATED=END" do
      alarm = %Alarm{
        action: :display,
        trigger: %{type: :duration, value: -300, related: :end},
        description: "Ending soon"
      }

      ics = ICalendar.Serialize.to_ics(alarm)

      assert ics =~ "TRIGGER;RELATED=END:-PT5M"
    end

    test "serializes EMAIL alarm with attendees" do
      alarm = %Alarm{
        action: :email,
        trigger: %{type: :duration, value: -3600, related: :start},
        summary: "Meeting reminder",
        description: "Your meeting starts soon",
        attendees: ["mailto:user@example.com", "mailto:other@example.com"]
      }

      ics = ICalendar.Serialize.to_ics(alarm)

      assert ics =~ "ACTION:EMAIL"
      assert ics =~ "SUMMARY:Meeting reminder"
      assert ics =~ "DESCRIPTION:Your meeting starts soon"
      assert ics =~ "ATTENDEE:mailto:user@example.com"
      assert ics =~ "ATTENDEE:mailto:other@example.com"
    end

    test "serializes alarm with repeat and duration" do
      alarm = %Alarm{
        action: :audio,
        trigger: %{type: :duration, value: -1800, related: :start},
        repeat: 3,
        duration: 300
      }

      ics = ICalendar.Serialize.to_ics(alarm)

      assert ics =~ "REPEAT:3"
      assert ics =~ "DURATION:PT5M"
    end

    test "serializes positive duration" do
      alarm = %Alarm{
        action: :display,
        trigger: %{type: :duration, value: 300, related: :end},
        description: "Post-event"
      }

      ics = ICalendar.Serialize.to_ics(alarm)

      assert ics =~ "TRIGGER;RELATED=END:PT5M"
    end

    test "serializes duration with days" do
      alarm = %Alarm{
        action: :display,
        trigger: %{type: :duration, value: -86400, related: :start},
        description: "1 day reminder"
      }

      ics = ICalendar.Serialize.to_ics(alarm)

      assert ics =~ "TRIGGER:-P1D"
    end

    test "serializes duration with hours" do
      alarm = %Alarm{
        action: :display,
        trigger: %{type: :duration, value: -7200, related: :start},
        description: "2 hour reminder"
      }

      ics = ICalendar.Serialize.to_ics(alarm)

      assert ics =~ "TRIGGER:-PT2H"
    end

    test "serializes alarm with absolute datetime trigger" do
      alarm = %Alarm{
        action: :display,
        trigger: %{type: :datetime, value: Timex.to_datetime({{2024, 1, 15}, {9, 30, 0}})},
        description: "Absolute time reminder"
      }

      ics = ICalendar.Serialize.to_ics(alarm)

      assert ics =~ "TRIGGER;VALUE=DATE-TIME:20240115T093000Z"
    end
  end

  describe "event with alarms serialization" do
    test "serializes event with alarm" do
      event = %Event{
        summary: "Test Event",
        dtstart: Timex.to_datetime({{2024, 1, 15}, {10, 0, 0}}),
        dtend: Timex.to_datetime({{2024, 1, 15}, {11, 0, 0}}),
        dtstamp: Timex.to_datetime({{2024, 1, 15}, {8, 0, 0}}),
        alarms: [
          %Alarm{
            action: :display,
            trigger: %{type: :duration, value: -600, related: :start},
            description: "Event reminder"
          }
        ]
      }

      ics = ICalendar.Serialize.to_ics(event)

      assert ics =~ "BEGIN:VEVENT"
      assert ics =~ "BEGIN:VALARM"
      assert ics =~ "ACTION:DISPLAY"
      assert ics =~ "TRIGGER:-PT10M"
      assert ics =~ "DESCRIPTION:Event reminder"
      assert ics =~ "END:VALARM"
      assert ics =~ "END:VEVENT"
    end

    test "serializes event with multiple alarms" do
      event = %Event{
        summary: "Test Event",
        dtstamp: Timex.to_datetime({{2024, 1, 15}, {8, 0, 0}}),
        alarms: [
          %Alarm{
            action: :display,
            trigger: %{type: :duration, value: -600, related: :start},
            description: "10 minute reminder"
          },
          %Alarm{
            action: :audio,
            trigger: %{type: :duration, value: -300, related: :start}
          }
        ]
      }

      ics = ICalendar.Serialize.to_ics(event)

      assert ics =~ "DESCRIPTION:10 minute reminder"
      assert ics =~ "ACTION:AUDIO"
    end
  end

  describe "round-trip" do
    test "parse and serialize produces equivalent alarms" do
      original_ics = """
      BEGIN:VCALENDAR
      BEGIN:VEVENT
      SUMMARY:Test Event
      DTSTART:20240115T100000Z
      DTEND:20240115T110000Z
      DTSTAMP:20240115T080000Z
      BEGIN:VALARM
      ACTION:DISPLAY
      TRIGGER:-PT10M
      DESCRIPTION:Event reminder
      END:VALARM
      END:VEVENT
      END:VCALENDAR
      """

      # Parse
      [event] = ICalendar.from_ics(original_ics)

      # Serialize
      serialized = ICalendar.to_ics(%ICalendar{events: [event]})

      # Parse again
      [reparsed] = ICalendar.from_ics(serialized)

      # Verify alarm is preserved
      assert [%Alarm{
               action: :display,
               trigger: %{value: -600},
               description: "Event reminder"
             }] = reparsed.alarms
    end
  end

  describe "malformed input handling" do
    test "unclosed VALARM block is discarded" do
      ics = """
      BEGIN:VCALENDAR
      BEGIN:VEVENT
      SUMMARY:Test Event
      DTSTART:20240115T100000Z
      BEGIN:VALARM
      ACTION:DISPLAY
      TRIGGER:-PT10M
      END:VEVENT
      END:VCALENDAR
      """

      # Should not crash, event should parse without the incomplete alarm
      [event] = ICalendar.from_ics(ics)

      assert event.summary == "Test Event"
      assert event.alarms == []
    end

    test "invalid duration trigger results in nil trigger" do
      ics = """
      BEGIN:VCALENDAR
      BEGIN:VEVENT
      SUMMARY:Test Event
      DTSTART:20240115T100000Z
      BEGIN:VALARM
      ACTION:DISPLAY
      TRIGGER:INVALID_DURATION
      DESCRIPTION:Bad trigger
      END:VALARM
      END:VEVENT
      END:VCALENDAR
      """

      [event] = ICalendar.from_ics(ics)

      assert length(event.alarms) == 1
      [alarm] = event.alarms

      assert alarm.action == :display
      assert alarm.description == "Bad trigger"
      assert alarm.trigger == %{type: :duration, value: nil, related: :start}
    end

    test "invalid datetime trigger results in nil trigger" do
      ics = """
      BEGIN:VCALENDAR
      BEGIN:VEVENT
      SUMMARY:Test Event
      DTSTART:20240115T100000Z
      BEGIN:VALARM
      ACTION:DISPLAY
      TRIGGER;VALUE=DATE-TIME:NOT_A_DATE
      DESCRIPTION:Bad datetime trigger
      END:VALARM
      END:VEVENT
      END:VCALENDAR
      """

      [event] = ICalendar.from_ics(ics)

      assert length(event.alarms) == 1
      [alarm] = event.alarms

      assert alarm.action == :display
      assert alarm.description == "Bad datetime trigger"
      assert alarm.trigger == nil
    end

    test "empty VALARM block creates alarm with defaults" do
      ics = """
      BEGIN:VCALENDAR
      BEGIN:VEVENT
      SUMMARY:Test Event
      DTSTART:20240115T100000Z
      BEGIN:VALARM
      END:VALARM
      END:VEVENT
      END:VCALENDAR
      """

      [event] = ICalendar.from_ics(ics)

      assert length(event.alarms) == 1
      [alarm] = event.alarms

      # Default struct values
      assert %Alarm{} = alarm
    end
  end
end
