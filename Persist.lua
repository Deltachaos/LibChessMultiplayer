local Lib = LibStub and LibStub:GetLibrary("LibChessMultiplayer-1.0", true)
local ns = Lib and Lib._ns
if not ns or ns.sealed then return end

local Chess = ns.Chess
local TEXT = ns.TEXT

local SNAPSHOT = 1

local function playerName(player)
    if type(player) ~= "table" then return nil end
    if type(player.name) == "string" and player.name ~= "" then return player.name end
    if player.Address then
        local address = player:Address()
        if type(address) == "string" and address ~= "" then return address end
    end
    return nil
end

local function intern(chess, name)
    if type(name) ~= "string" or name == "" then return nil end
    local player = chess.session:Intern(name)
    return player and chess:Peer(player) or nil
end

local function pendingOffer(game, kind)
    local ply = game[kind .. "Ply"]
    local answer = game[kind .. "Answer"]
    if type(ply) ~= "number" then return nil end
    if not answer or answer.state then return nil end
    return ply
end

local function restorePendingOffer(game, kind, ply)
    if type(ply) ~= "number" then return end
    game[kind .. "Ply"] = ply
    game[kind .. "Answer"] = ns.promise()
end

local function serializeGame(game)
    if not game or game.over then return nil end
    local name = playerName(game.player)
    if not name then return nil end
    local rec = {
        id = game.id,
        player = name,
        color = game.color,
        options = ns.names(game.options),
        using = ns.plain(game.settings, 0),
        isHost = game.isHost and true or nil,
        ranked = game.ranked and true or nil,
        ply = game.ply,
        paused = game.paused and true or nil,
    }
    if type(game.elo) == "number" then rec.elo = game.elo end
    if type(game.opponentElo) == "number" then rec.opponentElo = game.opponentElo end
    local drawPly = pendingOffer(game, "draw")
    local pausePly = pendingOffer(game, "pause")
    local resumePly = pendingOffer(game, "resume")
    if drawPly then rec.drawPly = drawPly end
    if pausePly then rec.pausePly = pausePly end
    if resumePly then rec.resumePly = resumePly end
    local pending = game.pendingMove
    local moveAnswer = game.moveAnswer
    if pending and type(pending.uci) == "string" and moveAnswer and not moveAnswer.state then
        rec.pendingMove = {
            uci = pending.uci,
            ply = pending.ply or game.movePly,
            times = ns.plain(pending.times, 0),
        }
    end
    return rec
end

local function collectGames(chess)
    local list = {}
    local seen = {}
    local function add(game)
        local rec = serializeGame(game)
        if not rec or seen[rec.id] then return end
        seen[rec.id] = true
        list[#list + 1] = rec
    end
    if type(chess.games) == "table" then
        for _, game in pairs(chess.games) do add(game) end
    end
    add(chess.game)
    table.sort(list, function(a, b)
        return (a.id or "") < (b.id or "")
    end)
    return list
end

local function serializeIdentity(chess, key, known)
    local name
    for _, player in pairs(chess.session.byKey or {}) do
        if chess:Key(player) == key then
            name = playerName(player)
            break
        end
    end
    if not name then name = key end
    local rec = {
        player = name,
        name = known.name,
        version = known.version,
        protocol = known.protocol,
        options = ns.names(known.options),
        labels = ns.plain(known.labels, 0),
    }
    if type(known.elo) == "number" then rec.elo = known.elo end
    return rec
end

function Chess:Serialize()
    local identities = {}
    for key, known in pairs(self.identities or {}) do
        identities[#identities + 1] = serializeIdentity(self, key, known)
    end
    table.sort(identities, function(a, b)
        return (a.player or "") < (b.player or "")
    end)

    local hosted
    if self.hosted and self.hosted.lobby and self.hosted.lobby.Id then
        local greeted = {}
        for key in pairs(self.hosted.greeted or {}) do
            if type(key) == "string" then greeted[#greeted + 1] = key end
        end
        table.sort(greeted)
        hosted = {
            id = self.hosted.lobby:Id(),
            started = self.hosted.started and true or nil,
            matchmake = self.hosted.matchmake and true or nil,
            greeted = greeted,
        }
    end

    local outgoing
    if self.outgoing and not self.outgoing.done then
        local name = playerName(self.outgoing.player)
        if name then
            outgoing = {
                id = self.outgoing.id,
                player = name,
                color = self.outgoing.color,
                ranked = self.outgoing.ranked and true or nil,
                using = ns.plain(self.outgoing.using, 0),
            }
            if type(self.outgoing.elo) == "number" then outgoing.elo = self.outgoing.elo end
        end
    end

    local incoming
    local offer = self.incoming
    if offer and not offer.done then
        local name = playerName(offer.player)
        if name then
            incoming = {
                id = offer.id,
                player = name,
                name = offer.name,
                version = offer.version,
                color = offer.color,
                ranked = offer.ranked and true or nil,
                using = ns.plain(offer.using, 0),
                options = ns.plain(offer.peerOptions, 0),
            }
            if type(offer.elo) == "number" then incoming.elo = offer.elo end
        end
    end

    local pendingStart
    local pending = self.pendingStart
    if pending then
        local name = playerName(pending.player)
        if name then
            pendingStart = {
                id = pending.id,
                player = name,
                color = pending.color,
                options = ns.names(pending.options),
                using = ns.plain(pending.using, 0),
                ranked = pending.ranked and true or nil,
            }
            if type(pending.elo) == "number" then pendingStart.elo = pending.elo end
            if type(pending.opponentElo) == "number" then pendingStart.opponentElo = pending.opponentElo end
        end
    end

    local joining
    if self.joining and type(self.joining.id) == "string" then
        joining = {
            id = self.joining.id,
            info = ns.plain(self.joining.info, 0),
        }
        if type(self.joining.elo) == "number" then joining.elo = self.joining.elo end
    end

    return {
        v = SNAPSHOT,
        name = self.name,
        session = self.session:Serialize(),
        elo = self.elo,
        busy = self.busy and true or nil,
        seq = self._seq,
        identities = identities,
        game = serializeGame(self.game),
        games = collectGames(self),
        hosted = hosted,
        outgoing = outgoing,
        incoming = incoming,
        pendingStart = pendingStart,
        joining = joining,
    }
end

function Chess:Deserialize(data)
    if type(data) ~= "table" or data.v ~= SNAPSHOT then return false end
    if data.name and data.name ~= self.name then return false end
    if type(data.session) == "table" then
        if not self.session:Deserialize(data.session) then return false end
    end

    self.identities = {}
    self.queries = {}
    self.outgoing = nil
    self.incoming = nil
    self.pendingStart = nil
    self.joining = nil
    self.hosted = nil
    self.matchmake = nil
    self.games = {}
    self.game = nil
    if type(data.elo) == "number" and data.elo >= 0 then self.elo = data.elo end
    self.busy = data.busy and true or false
    if type(data.seq) == "number" then self._seq = data.seq end

    local recs = data.identities or {}
    for i = 1, #recs do
        local rec = recs[i]
        local player = intern(self, rec.player)
        if player then self:Remember(player, rec) end
    end

    local hosted = data.hosted
    if type(hosted) == "table" and type(hosted.id) == "string" then
        local lobby = self.session:GetLobby(hosted.id)
        if lobby then
            ns.attachLobby(lobby)
            local greeted = {}
            local names = hosted.greeted or {}
            for i = 1, #names do
                if type(names[i]) == "string" then greeted[names[i]] = true end
            end
            self.hosted = {
                lobby = lobby,
                started = hosted.started and true or false,
                matchmake = hosted.matchmake and true or nil,
                greeted = greeted,
            }
        end
    end

    local joining = data.joining
    if type(joining) == "table" and type(joining.id) == "string" then
        self.joining = {
            id = joining.id,
            info = joining.info,
            callbacks = {},
            elo = ns.resolveElo(joining.elo),
        }
    end

    local function restoreGame(rec)
        if type(rec) ~= "table" or type(rec.id) ~= "string" then return end
        if self.games[rec.id] then
            self.game = self.games[rec.id]
            return
        end
        local player = intern(self, rec.player)
        if not player then return end
        local game = self:MakeGame(
            player,
            rec.id,
            rec.color,
            ns.toSet(rec.options),
            rec.using,
            rec.isHost,
            rec.ranked
        )
        game.ply = tonumber(rec.ply) or 0
        game.paused = rec.paused and true or false
        game.elo = ns.resolveElo(rec.elo)
        game.opponentElo = ns.resolveElo(rec.opponentElo)
        game.restored = true
        restorePendingOffer(game, "draw", rec.drawPly)
        restorePendingOffer(game, "pause", rec.pausePly)
        restorePendingOffer(game, "resume", rec.resumePly)
        local pending = rec.pendingMove
        if type(pending) == "table" and ns.validUci(pending.uci) then
            game.pendingMove = {
                uci = pending.uci,
                ply = tonumber(pending.ply) or game.ply,
                times = pending.times,
            }
            game.movePly = game.pendingMove.ply
            game.moveAnswer = ns.promise()
            if game.WatchMove then game:WatchMove(game.moveAnswer) end
        end
        self.games[game.id] = game
        self.game = game
    end

    if type(data.games) == "table" then
        for i = 1, #data.games do restoreGame(data.games[i]) end
    end
    restoreGame(data.game)

    local pendingStart = data.pendingStart
    if type(pendingStart) == "table" and type(pendingStart.id) == "string" and not self.games[pendingStart.id] then
        local player = intern(self, pendingStart.player)
        if player then
            self.pendingStart = {
                id = pendingStart.id,
                player = player,
                color = pendingStart.color,
                options = ns.toSet(pendingStart.options),
                using = pendingStart.using,
                ranked = pendingStart.ranked == true,
                elo = ns.resolveElo(pendingStart.elo),
                opponentElo = ns.resolveElo(pendingStart.opponentElo),
            }
        end
    end

    local outgoing = data.outgoing
    if type(outgoing) == "table" and type(outgoing.id) == "string" and not self.games[outgoing.id] then
        local player = intern(self, outgoing.player)
        if player then
            local restored = {
                id = outgoing.id,
                player = player,
                color = outgoing.color or "white",
                ranked = outgoing.ranked == true,
                using = type(outgoing.using) == "table" and outgoing.using or {},
                elo = ns.resolveElo(outgoing.elo),
                callbacks = {},
                done = false,
            }
            self.outgoing = restored
            self.session:After(ns.CHALLENGE_TIMEOUT, function()
                if restored.done then return end
                self:FailOutgoing(restored, "timeout", TEXT.timeout)
                self:Send(player, { t = "cancel", id = restored.id })
            end)
        end
    end

    local incoming = data.incoming
    if type(incoming) == "table" and type(incoming.id) == "string" and not self.games[incoming.id] then
        local player = intern(self, incoming.player)
        if player then
            local offer = self:Offer(player, {
                id = incoming.id,
                name = incoming.name,
                version = incoming.version,
                color = incoming.color,
                ranked = incoming.ranked,
                using = incoming.using,
                options = incoming.options,
                elo = incoming.elo,
            })
            self.incoming = offer
            if self.onChallenge then
                self.onChallenge(offer)
            else
                offer:Decline()
            end
        end
    end

    if self.hosted then self:ReviewGuests() end
    if self.SyncTimeout then self:SyncTimeout() end
    return true
end

ns.sealed = true
