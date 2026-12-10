// ActivityDays.swift: Activity grouped by day, newest day first and newest event first within a day.
import type { ActivityEvent } from "./api.ts";
import { by } from "../text.ts";

export interface ActivityDay {
    /** The start of the day; also the id. */
    day: Date;
    events: ActivityEvent[];
}

/** The start of `date`'s day in the device's time zone, as `Calendar.current` reads it. */
export const localStartOfDay = (date: Date): Date => new Date(date.getFullYear(), date.getMonth(), date.getDate());

export const ActivityDay = {
    group(events: readonly ActivityEvent[], startOfDay: (date: Date) => Date = localStartOfDay): ActivityDay[] {
        const days = new Map<number, ActivityDay>();
        for (const event of events) {
            const day = startOfDay(event.occurredAt);
            const entry = days.get(day.getTime()) ?? { day, events: [] };
            entry.events.push(event);
            days.set(day.getTime(), entry);
        }
        const newestFirst = by<ActivityEvent>((l, r) =>
            l.occurredAt.getTime() === r.occurredAt.getTime() ? l.id < r.id : l.occurredAt.getTime() > r.occurredAt.getTime());
        return [...days.values()]
            .map((entry) => ({ day: entry.day, events: entry.events.sort(newestFirst) }))
            .sort((l, r) => r.day.getTime() - l.day.getTime());
    },
};
