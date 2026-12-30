-- Like the previous server: allow three of each action in a rolling minute.
-- The fourth eligible attempt is blocked and permanently bans its staff actor.
return { windowSeconds = 60, maxBans = 3, maxKicks = 3 }
