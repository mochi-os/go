# Copyright © 2026 Mochisoft OÜ
# SPDX-License-Identifier: AGPL-3.0-only
# This file is part of Mochi, licensed under the GNU AGPL v3 with the
# Mochi Application Interface Exception - see license.txt and license-exception.md.

# Mochi Go (Weiqi) app

# Trust model: the frontend engine is the rules authority; the server validates
# shape only, never move legality - a modified client can submit any state, by
# design. Enforced here: only listed players reach a game, inbound state is
# bound to one of them, ordering/dedup, field validation. The protocol itself -
# ordering, snapshots, reconciliation - is shared with chess and words in
# lib/games.star.

# Fires the live-update websocket for 'message' and 'move' inserts (via
# mochi.db.commit.fire). System messages (resign, draw offers) stay on direct
# mochi.websocket.write. Every frame that adds a chat row carries the row's id,
# so a client tells two rows apart however alike they are.
def go_commit_hook(table, kind, row_uid):
	if table != "messages" or kind != "insert" or not row_uid:
		return
	message = mochi.db.row("select * from messages where id=?", row_uid)
	if not message:
		return
	game = mochi.db.row("select key, fen, previous_fen, sgf, captures_black, captures_white, status, winner, draw_offer, scoring, score_black, score_white from games where id=?", message["game"])
	if not game:
		return
	if message["type"] == "message":
		mochi.websocket.write(game["key"], {
			"type": "message",
			"id": message["id"],
			"created": message["created"],
			"member": message["member"],
			"name": message["name"],
			"body": message["body"],
		})
	elif message["type"] == "move":
		mochi.websocket.write(game["key"], {
			"type": "move",
			"id": message["id"],
			"created": message["created"],
			"member": message["member"],
			"name": message["name"],
			"body": message["body"],
			"event": message["event"] or "",
			"fen": game["fen"],
			"previous_fen": game["previous_fen"] or "",
			"sgf": game["sgf"],
			"captures_black": game["captures_black"],
			"captures_white": game["captures_white"],
			"status": game["status"],
			"winner": game["winner"] or "",
			"draw_offer": game["draw_offer"] or "",
			"scoring": game["scoring"] or "",
			"score_black": game["score_black"] if game["score_black"] != None else "",
			"score_white": game["score_white"] if game["score_white"] != None else "",
		})

# Lazy hook registration; the call to mochi.db.commit.hook needs a
# user/app context that's only present during a real request, not at
# module load. Re-registering on every call is a plain assignment on
# the AppVersion struct - cheap and idempotent at the framework level.
def go_ensure_commit_hook():
	mochi.db.commit.hook("go_commit_hook")

def database_upgrade(version):
	if version == 5:
		# Scoring agreement. Two passes now propose a score rather than declaring
		# a result: score_black/score_white hold the proposal, scoring holds the
		# identity of whoever has accepted it. Both accept to finish; either
		# resumes play, which is how the rules of Go settle a disagreement about
		# which stones are dead.
		columns = []
		for column in mochi.db.table("games"):
			columns.append(column["name"])
		if "score_black" not in columns:
			mochi.db.execute("alter table games add column score_black real")
		if "score_white" not in columns:
			mochi.db.execute("alter table games add column score_white real")
		if "scoring" not in columns:
			mochi.db.execute("alter table games add column scoring text")
	if version == 4:
		# Version tuple columns (writer, event) - see lib/games.star.
		columns = []
		for column in mochi.db.table("games"):
			columns.append(column["name"])
		if "writer" not in columns:
			mochi.db.execute("alter table games add column writer text not null default ''")
		if "event" not in columns:
			mochi.db.execute("alter table games add column event text not null default ''")
	if version == 3:
		# Monotonic revision, bumped by every state change and carried on
		# every outbound event. Local writes compare-and-swap on the value
		# they read; inbound writes apply only when they carry a higher one.
		# Existing rows start at 0 on both peers, so they stay in step.
		found = False
		for column in mochi.db.table("games"):
			if column["name"] == "revision":
				found = True
		if not found:
			mochi.db.execute("alter table games add column revision integer not null default 0")
	if version == 2:
		# Drop the broadcast tables left in the app data DB when broadcast state moved
		# to the per-app system DB - stale copies mislead diagnosis.
		for table in ["sequence", "log", "acknowledged", "received"]:
			mochi.db.execute("drop table if exists " + table)

# Create database
def database_create():
	mochi.db.execute("""create table if not exists games (
		id text not null primary key,
		identity text not null,
		identity_name text not null,
		opponent text not null,
		opponent_name text not null,
		black text not null,
		board_size integer not null default 19,
		komi real not null default 6.5,
		status text not null default 'active',
		winner text,
		fen text not null,
		previous_fen text,
		sgf text not null default '',
		captures_black integer not null default 0,
		captures_white integer not null default 0,
		draw_offer text,
		score_black real,
		score_white real,
		scoring text,
		key text not null,
		revision integer not null default 0,
		writer text not null default '',
		event text not null default '',
		updated integer not null,
		created integer not null
	)""")
	mochi.db.execute("create index if not exists games_updated on games( updated )")
	mochi.db.execute("create index if not exists games_identity on games( identity )")
	mochi.db.execute("create index if not exists games_opponent on games( opponent )")

	mochi.db.execute("""create table if not exists messages (
		id text not null primary key,
		game references games( id ),
		member text not null,
		name text not null,
		body text not null,
		type text not null default 'message',
		event text not null default '',
		created integer not null
	)""")
	mochi.db.execute("create index if not exists messages_game_created on messages( game, created )")

def get_opponent(game, user_id):
	if game["identity"] == user_id:
		return game["opponent"]
	return game["identity"]

GAME_COLUMNS = ["fen", "previous_fen", "sgf", "captures_black", "captures_white", "status", "winner", "draw_offer", "score_black", "score_white", "scoring"]
GAME_TERMINAL = ["finished", "resigned", "draw"]

# Statuses a move, a pass, or an inbound move event may declare. Both terminal
# states a player reaches by PLAYING belong here: 'finished' when someone won on
# the board, and 'draw' when the score tied - two passes with an integral komi.
# 'resigned' is absent because it has its own action, and anything else is
# absent so a peer cannot invent a status. One list, used at all three sites:
# it was three copies, 'draw' was added to GAME_TERMINAL and to game_state's
# validation but to none of the copies, and a tied game was silently reopened.
# 'scoring' is where two passes now land: the score is a proposal both players
# must accept, not a result. It is deliberately NOT in GAME_TERMINAL - a game
# being scored is still live, and either player can resume play from it.
GAME_DECLARABLE = ["active", "finished", "draw", "scoring"]

# The longest decimal a peer's score or komi may be. The "numeric" pattern
# admits any run of digits, and float() raises on one past the float range
# (about 309 digits), aborting the handler. A real figure is short, but the
# shortest form of a float can still run to 18 characters (komi 0.14 makes
# white's 1 a 1.1400000000000001), and a bound under that refused a
# legitimate proposal on the opponent's side for good.
SCORE_LENGTH = 32

# Columns a websocket payload may carry. Everything this game holds is
# visible to both players, so the public set is the whole snapshot -
# unlike words, which must hold back racks and the bag.
GAME_PUBLIC = GAME_COLUMNS

def game_players(game):
	"""Entities entitled to write this game's state."""
	return [game["identity"], game["opponent"]]

def player_name(game, id):
	"""A player's name from our own row. Events carry a name too, but the row is what the recipient chose to store when the game was created, so a peer cannot rename itself per move."""
	return game["identity_name"] if id == game["identity"] else game["opponent_name"]

def game_snapshot_valid(game, state):
	"""Validate a complete inbound snapshot before it can replace our row."""
	# Every text column is text before anything else looks at it, so an empty
	# value can only be "": a list or a number passed the falsy tests below, and
	# was then bound into the update or stored and sent on in every later
	# snapshot.
	for column in ["fen", "previous_fen", "sgf", "status", "winner", "draw_offer", "scoring"]:
		if not textual(state[column]):
			return False
	if not valid_fen(state["fen"], game["board_size"]):
		return False
	if state["previous_fen"] and not valid_fen(state["previous_fen"], game["board_size"]):
		return False
	if len(state["sgf"]) > 10000:
		return False
	if not mochi.text.valid(str(state["captures_black"]), "integer"):
		return False
	if not mochi.text.valid(str(state["captures_white"]), "integer"):
		return False
	# A 19x19 board holds 361 stones, so a capture count past that is not a
	# game state, whatever the tuple says.
	if int(state["captures_black"]) < 0 or int(state["captures_black"]) > 361:
		return False
	if int(state["captures_white"]) < 0 or int(state["captures_white"]) > 361:
		return False
	if state["status"] not in GAME_DECLARABLE + ["resigned"]:
		return False
	players = [game["identity"], game["opponent"]]
	if state["winner"] and state["winner"] not in players:
		return False
	if state["draw_offer"] and state["draw_offer"] not in players:
		return False
	if state["scoring"] and state["scoring"] not in players:
		return False
	for score in [state["score_black"], state["score_white"]]:
		if score == "":
			continue
		if len(str(score)) > SCORE_LENGTH or not mochi.text.valid(str(score), "numeric"):
			return False
	return True

# What lib/games.star needs of this app.
GAME = {
	"service": "go",
	"columns": GAME_COLUMNS,
	"terminal": GAME_TERMINAL,
	"public": GAME_PUBLIC,
	"players": game_players,
	"valid": game_snapshot_valid,
	"name": player_name,
	"hook": go_ensure_commit_hook,
	"outsider": "errors.not_a_player_in_this_game",
}

# Load game by ID from action input, validate ID and player access
def load_game(a):
	return game_load(GAME, a)

# Generate empty board FEN for given size
def empty_board(size):
	row = "." * size
	rows = "/".join([row] * size)
	return rows + " b 0 0 - 0"

# Validate a Go board FEN string
def valid_fen(fen, size=None):
	"""Six-field Go FEN on a 9, 13 or 19 board. size binds the board to the game's own: a snapshot from another size passes every other check and then draws as a corrupted board."""
	if not textual(fen):
		return False
	if not fen or len(fen) > 1000:
		return False
	parts = fen.split(" ")
	# Require all six fields: the move paths read parts[1] for the turn and default
	# to "b" when absent, so a board-only FEN locks White out permanently.
	if len(parts) != 6:
		return False
	if parts[1] not in ["b", "w"]:
		return False
	rows = parts[0].split("/")
	if len(rows) not in [9, 13, 19]:
		return False
	if size != None and len(rows) != size:
		return False
	for row in rows:
		if len(row) != len(rows):
			return False
		for ch in row.elems():
			if ch not in [".", "B", "W"]:
				return False
	return True

def action_user_asset(a):
	return game_asset(GAME, a)

# Create new game
def action_create(a):
	opponent = a.input("opponent")
	if not mochi.text.valid(opponent, "entity"):
		a.error.label(400, "errors.invalid_opponent")
		return

	if opponent == a.user.identity.id:
		a.error.label(400, "errors.cannot_play_against_yourself")
		return

	# Verify opponent is a friend
	friend = mochi.service.call("friends", "get", a.user.identity.id, opponent)
	if not friend:
		a.error.label(400, "errors.can_only_play_with_friends")
		return

	opponent_name = friend["name"]

	# Board size
	board_size = 19
	board_size_str = a.input("board_size", "")
	if board_size_str:
		if not mochi.text.valid(board_size_str, "integer"):
			a.error.label(400, "errors.invalid_board_size")
			return
		board_size = int(board_size_str)
	if board_size not in [9, 13, 19]:
		a.error.label(400, "errors.invalid_board_size")
		return

	# Komi
	komi = 6.5
	komi_str = a.input("komi", "")
	if komi_str:
		if not mochi.text.valid(komi_str, "numeric"):
			a.error.label(400, "errors.invalid_komi")
			return
		komi = float(komi_str)
		if komi < 0 or komi > 10:
			a.error.label(400, "errors.komi_must_be_between_0_and_10")
			return

	# Randomly assign black (black goes first in Go); fair 50/50
	if mochi.random.integer(0, 1) == 0:
		black = a.user.identity.id
	else:
		black = opponent

	game_id = mochi.uid()
	now = mochi.time.now()
	key = mochi.random.alphanumeric(16)
	fen = empty_board(board_size)

	mochi.db.execute(
		"insert into games ( id, identity, identity_name, opponent, opponent_name, black, board_size, komi, fen, key, updated, created ) values ( ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ? )",
		game_id, a.user.identity.id, a.user.identity.name, opponent, opponent_name, black, board_size, komi, fen, key, now, now
	)

	# Send new game event to opponent
	mochi.message.send(
		{"from": a.user.identity.id, "to": opponent, "service": "go", "event": "new"},
		{"id": game_id, "identity": a.user.identity.id, "identity_name": a.user.identity.name, "opponent": opponent, "opponent_name": opponent_name, "black": black, "board_size": board_size, "komi": komi, "fen": fen, "created": now}
	)

	return {
		"data": {"id": game_id, "black": black}
	}

# List games
def action_list(a):
	games = mochi.db.rows("""
		select id, identity, identity_name, opponent, opponent_name, black, board_size, komi, status, winner, fen, captures_black, captures_white, draw_offer, updated, created from games
		where identity = ? or opponent = ?
		order by updated desc
	""", a.user.identity.id, a.user.identity.id)

	return {
		"data": games
	}

# View a game
def action_view(a):
	game = load_game(a)
	if not game:
		return

	mochi.service.call("notifications", "clear/object", game["id"])

	return {
		"data": {"game": game, "identity": a.user.identity.id}
	}

# Get messages for a game with cursor-based pagination
def action_messages(a):
	return game_messages(GAME, a)

# Send a chat message
def action_send(a):
	return chat_send(GAME, a)

# Make a move (place a stone)
def action_move(a):
	game = load_game(a)
	if not game:
		return

	if game["status"] != "active":
		a.error.label(400, "errors.game_is_not_active")
		return

	# Validate turn — board state metadata has turn indicator
	fen_parts = game["fen"].split(" ")
	turn = fen_parts[1] if len(fen_parts) > 1 else "b"
	player_color = "b" if game["black"] == a.user.identity.id else "w"
	if turn != player_color:
		a.error.label(400, "errors.not_your_turn")
		return

	# Get move data from frontend (frontend validates with go-engine)
	fen = a.input("fen")
	previous_fen = a.input("previous_fen", "")
	sgf = a.input("sgf", "")
	captures_black = a.input("captures_black", "0")
	captures_white = a.input("captures_white", "0")
	move_label = a.input("move_label", "")
	status = a.input("status", "")
	winner = a.input("winner", "")

	if len(move_label) > 20 or (move_label and not mochi.text.valid(move_label, "line")):
		a.error.label(400, "errors.invalid_move_label")
		return
	if not fen or not valid_fen(fen, game["board_size"]):
		a.error.label(400, "errors.invalid_board_state")
		return
	if previous_fen and not valid_fen(previous_fen, game["board_size"]):
		a.error.label(400, "errors.invalid_previous_board_state")
		return
	if len(sgf) > 10000:
		a.error.label(400, "errors.sgf_too_long")
		return

	if not mochi.text.valid(captures_black, "integer") or not mochi.text.valid(captures_white, "integer"):
		a.error.label(400, "errors.invalid_captures")
		return
	# Same 0..361 bound as the inbound path: a wider value stored here is rejected
	# by every peer and carried forward by each later snapshot, forking the game
	# permanently.
	if int(captures_black) < 0 or int(captures_black) > 361 or int(captures_white) < 0 or int(captures_white) > 361:
		a.error.label(400, "errors.invalid_captures")
		return

	# Validate status and winner
	new_status = status if status in GAME_DECLARABLE else "active"
	players = [game["identity"], game["opponent"]]
	new_winner = winner if winner in players else None

	go_ensure_commit_hook()
	now = mochi.time.now()
	# Compare-and-swap on the version tuple the turn was validated against:
	# HTTP actions are not serialised per (user, app), so concurrent moves would
	# otherwise both pass the turn check. Every state change advances the tuple,
	# a resignation or a draw offer included, so a move made against a row one
	# of them has since changed loses the swap.
	state = game_write(GAME, game, {"fen": fen, "previous_fen": previous_fen, "sgf": sgf,
		"captures_black": int(captures_black), "captures_white": int(captures_white),
		"status": new_status, "winner": new_winner, "draw_offer": None}, a.user.identity.id, now)
	if state == None:
		a.error.label(409, "errors.game_state_changed")
		return


	# Insert move message
	id = mochi.uid()
	mochi.db.execute("insert into messages ( id, game, member, name, body, type, created ) values ( ?, ?, ?, ?, ?, 'move', ? )", id, game["id"], a.user.identity.id, a.user.identity.name, move_label, now)

	# go_commit_hook sends the live frame from this row, reading the games row
	# for fen, sgf, captures, status and winner.
	mochi.db.commit.fire("messages", "insert", id)

	other = get_opponent(game, a.user.identity.id)

	# No row id: the opponent keys its own row, since an id chosen here could
	# name a row it already holds.
	p2p_data = {
		"game": game["id"], "created": now, "name": a.user.identity.name,
		"body": move_label,
		# Retained for peers that predate the snapshot. Read from our own row,
		# not from the client-supplied previous_fen.
		"parent": game["fen"]
	}
	# The complete post-move state plus its version tuple. Merged last so the
	# snapshot is authoritative over anything named above.
	for key, value in state.items():
		p2p_data[key] = value
	mochi.message.send(
		{"from": a.user.identity.id, "to": other, "service": "go", "event": "move"},
		p2p_data
	)

	return {
		"data": {"id": id}
	}

# Pass turn
def action_pass(a):
	game = load_game(a)
	if not game:
		return

	if game["status"] != "active":
		a.error.label(400, "errors.game_is_not_active")
		return

	# Validate turn
	fen_parts = game["fen"].split(" ")
	turn = fen_parts[1] if len(fen_parts) > 1 else "b"
	player_color = "b" if game["black"] == a.user.identity.id else "w"
	if turn != player_color:
		a.error.label(400, "errors.not_your_turn")
		return

	# Get data from frontend
	fen = a.input("fen")
	sgf = a.input("sgf", "")
	status = a.input("status", "")
	winner = a.input("winner", "")
	score_black = a.input("score_black", "")
	score_white = a.input("score_white", "")

	if not fen or not valid_fen(fen, game["board_size"]):
		a.error.label(400, "errors.invalid_board_state")
		return
	if len(sgf) > 10000:
		a.error.label(400, "errors.sgf_too_long")
		return

	if score_black and not mochi.text.valid(score_black, "numeric"):
		a.error.label(400, "errors.invalid_score")
		return
	if score_white and not mochi.text.valid(score_white, "numeric"):
		a.error.label(400, "errors.invalid_score")
		return

	new_status = status if status in GAME_DECLARABLE else "active"
	players = [game["identity"], game["opponent"]]
	new_winner = winner if winner in players else None

	go_ensure_commit_hook()
	now = mochi.time.now()
	changes = {"fen": fen, "previous_fen": game["fen"], "sgf": sgf,
		"status": new_status, "winner": new_winner, "draw_offer": None}
	if new_status == "scoring":
		# The score is a proposal, so it has to be stored: both players confirm
		# the same numbers, and the winner is derived from them on acceptance.
		# No acceptance carries over from an earlier proposal.
		changes["score_black"] = float(score_black) if score_black else None
		changes["score_white"] = float(score_white) if score_white else None
		changes["scoring"] = None
	state = game_write(GAME, game, changes, a.user.identity.id, now)
	if state == None:
		a.error.label(409, "errors.game_state_changed")
		return


	# Insert move message. The event marks the row as a pass, which every
	# client words in its own viewer's language, so the body holds no prose.
	id = mochi.uid()
	mochi.db.execute("insert into messages ( id, game, member, name, body, type, event, created ) values ( ?, ?, ?, ?, '', 'move', 'pass', ? )", id, game["id"], a.user.identity.id, a.user.identity.name, now)

	# go_commit_hook fires the websocket from the row; the score extras are not
	# stored and the frontend does not consume them (score comes from the FEN).
	mochi.db.commit.fire("messages", "insert", id)

	other = get_opponent(game, a.user.identity.id)

	msg_data = {
		"game": game["id"], "created": now, "name": a.user.identity.name,
		"pass": True,
	}
	# The snapshot is the wire's only truth: a score proposal is already in it
	# when the status is scoring, and on any other pass the stored scores must
	# not be replaced by an input the row never took.
	for key, value in state.items():
		msg_data[key] = value
	mochi.message.send(
		{"from": a.user.identity.id, "to": other, "service": "go", "event": "move"},
		msg_data
	)

	return {
		"data": {"id": id}
	}

# Resign
def action_resign(a):
	return game_resign(GAME, a)

# Offer a draw
def action_draw_offer(a):
	return draw_offer(GAME, a)

# Accept a draw offer
def action_draw_accept(a):
	return draw_accept(GAME, a)

# Decline a draw offer
def action_draw_decline(a):
	return draw_decline(GAME, a)

# score_result(game) -> (status, winner): the outcome the stored proposal implies.
# White's figure already carries komi (the client adds it before proposing), so
# this is a plain comparison; equal scores are a draw with no winner.
def score_result(game):
	black = game["score_black"] or 0
	white = game["score_white"] or 0
	if black == white:
		return "draw", None
	winner_is_black = black > white
	if game["black"] == game["identity"]:
		return "finished", game["identity"] if winner_is_black else game["opponent"]
	return "finished", game["opponent"] if winner_is_black else game["identity"]

# fen_resumed(fen) -> string: the same position with the consecutive-pass count
# (field 5) back to zero, so resuming play does not re-enter scoring on the spot.
def fen_resumed(fen):
	parts = fen.split(" ")
	if len(parts) != 6:
		return fen
	parts[5] = "0"
	return " ".join(parts)

# Accept the proposed score. The game ends only when BOTH players have.
def action_score_accept(a):
	game = load_game(a)
	if not game:
		return

	if game["status"] != "scoring":
		a.error.label(400, "errors.game_is_not_being_scored")
		return

	if game["scoring"] == a.user.identity.id:
		a.error.label(400, "errors.you_already_accepted_the_score")
		return

	other = get_opponent(game, a.user.identity.id)
	now = mochi.time.now()

	if game["scoring"] == other:
		status, winner = score_result(game)
		changes = {"status": status, "winner": winner, "scoring": None}
		msg = mochi.app.label("notifications.body.score_agreed")
		event = "score_agreed"
	else:
		changes = {"scoring": a.user.identity.id}
		msg = mochi.app.label("notifications.body.score_accepted")
		event = "score_accept"

	go_ensure_commit_hook()
	state = game_write(GAME, game, changes, a.user.identity.id, now)
	if state == None:
		a.error.label(409, "errors.game_state_changed")
		return

	id = mochi.uid()
	mochi.db.execute("insert into messages ( id, game, member, name, body, type, event, created ) values ( ?, ?, ?, ?, ?, 'system', ?, ? )", id, game["id"], a.user.identity.id, a.user.identity.name, msg, event, now)

	# The public columns only, as duel_system sends: the written state also
	# carries the version tuple, whose event id would replace this row's marker
	# and leave open clients wording the line from the stored English body.
	ws_data = {"type": "system", "id": id, "event": event, "name": a.user.identity.name, "created": now, "body": msg}
	for key in GAME_PUBLIC:
		ws_data[key] = state[key]
	mochi.websocket.write(game["key"], ws_data)

	p2p_data = {"game": game["id"], "created": now, "body": msg}
	for key, value in state.items():
		p2p_data[key] = value
	mochi.message.send(
		{"from": a.user.identity.id, "to": other, "service": "go", "event": "score/accept"},
		p2p_data
	)

	return {
		"data": {"success": True}
	}

# Refuse the proposed score and play on. This is how the rules of Go settle a
# disagreement about which stones are dead: you resume and capture them.
def action_score_resume(a):
	game = load_game(a)
	if not game:
		return

	if game["status"] != "scoring":
		a.error.label(400, "errors.game_is_not_being_scored")
		return

	other = get_opponent(game, a.user.identity.id)
	now = mochi.time.now()

	go_ensure_commit_hook()
	state = game_write(GAME, game, {"status": "active", "scoring": None, "winner": None,
		"score_black": None, "score_white": None, "fen": fen_resumed(game["fen"])},
		a.user.identity.id, now)
	if state == None:
		a.error.label(409, "errors.game_state_changed")
		return

	id = mochi.uid()
	msg = mochi.app.label("notifications.body.score_resumed")
	mochi.db.execute("insert into messages ( id, game, member, name, body, type, event, created ) values ( ?, ?, ?, ?, ?, 'system', 'score_resume', ? )", id, game["id"], a.user.identity.id, a.user.identity.name, msg, now)

	# The public columns only, as action_score_accept sends.
	ws_data = {"type": "system", "id": id, "event": "score_resume", "name": a.user.identity.name, "created": now, "body": msg}
	for key in GAME_PUBLIC:
		ws_data[key] = state[key]
	mochi.websocket.write(game["key"], ws_data)

	p2p_data = {"game": game["id"], "created": now, "body": msg}
	for key, value in state.items():
		p2p_data[key] = value
	mochi.message.send(
		{"from": a.user.identity.id, "to": other, "service": "go", "event": "score/resume"},
		p2p_data
	)

	return {
		"data": {"success": True}
	}

# Delete a finished game
def action_delete(a):
	return game_delete(GAME, a)

# P2P Events

# Received a new game event
def event_new(e):
	f = mochi.service.call("friends", "get", e.header("to"), e.header("from"))
	if not f:
		return

	# Every field is decoded JSON under the peer's control: mochi.text.valid
	# raises on a non-string, which would abort the handler and mail the
	# administrator on every redelivery, so each is read as text first.
	game_id = str(e.content("id") or "")
	if not mochi.text.valid(game_id, "id"):
		return

	identity = str(e.content("identity") or "")
	if not mochi.text.valid(identity, "entity"):
		return

	opponent = str(e.content("opponent") or "")
	if not mochi.text.valid(opponent, "entity"):
		return

	opponent_name = str(e.content("opponent_name") or "")
	if not mochi.text.valid(opponent_name, "name"):
		return

	black = str(e.content("black") or "")
	if not mochi.text.valid(black, "entity"):
		return
	# Bind black to this game's two players. Well-formed is not enough: a peer
	# naming a third entity makes the recipient permanently white, so the sender
	# always moves first regardless of the 50/50 draw. Matches the identity and
	# opponent binds below, and every other peer-supplied identity in this file.
	if black not in [identity, opponent]:
		return

	board_size = e.content("board_size")
	if board_size:
		if not mochi.text.valid(str(board_size), "integer"):
			return
		board_size = int(board_size)
	else:
		board_size = 19
	if board_size not in [9, 13, 19]:
		return

	# Absent, not falsy: a komi of 0 is a real choice, and the truthiness test
	# that stood here turned it into the 6.5 default on the opponent's host.
	komi = e.content("komi")
	if komi != None and komi != "":
		if len(str(komi)) > SCORE_LENGTH or not mochi.text.valid(str(komi), "numeric"):
			return
		komi = float(str(komi))
		if komi < 0 or komi > 10:
			return
	else:
		komi = 6.5

	fen = e.content("fen")
	if fen:
		if not valid_fen(fen, board_size):
			return
	else:
		fen = empty_board(board_size)

	created = event_created(e, mochi.time.now())
	if created == None:
		return

	# Verify the recipient is one of the two players - a friend must not be able
	# to plant a game row in which this user is not a participant.
	if e.header("to") not in [identity, opponent]:
		return

	# ...and that the sender is the creator. The friend check above only proves
	# the sender is OUR friend: naming us as the creator would plant a game we
	# never started, under whatever creator name the sender chose. The creator's
	# name is the friend record's, not the wire's, for the same reason.
	if e.header("from") != identity:
		return
	identity_name = str(f["name"] or "")
	if not mochi.text.valid(identity_name, "name"):
		return

	result = mochi.db.execute(
		"insert or ignore into games ( id, identity, identity_name, opponent, opponent_name, black, board_size, komi, fen, key, updated, created ) values ( ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ? )",
		game_id, identity, identity_name, opponent, opponent_name, black, board_size, komi, fen, mochi.random.alphanumeric(16), mochi.time.now(), created
	)
	if result == 0:
		return

	notify("activity", game_id, mochi.app.label("notifications.title.game"), mochi.app.label("notifications.body.started_game", name=identity_name), "/go/" + game_id, event_id="game:" + game_id, name=identity_name)

# Received a move event
def event_move(e):
	game = game_event(GAME, e)
	if not game:
		return
	sender = e.header("from")

	fen = e.content("fen")
	sgf = e.content("sgf") or ""
	# A pass is flagged with `pass`; the payload's `event` is the game's version
	# tuple, not the row's marker. A pass has no label: every client words it
	# from the marker in its own viewer's language.
	passed = e.content("pass") == True
	# Cap the move label at 20, the limit the local move path applies; it lands in
	# the kill feed and the notification.
	body = "" if passed else event_body(e.content("body"), 20, "")
	previous_fen = e.content("previous_fen") or None

	# Everything below this point is a gate, not a value: game_apply re-reads and
	# re-validates fen, previous_fen, sgf, status, winner and both capture counts
	# from the snapshot, so a local copy would be discarded. Refuse a malformed
	# event here rather than carrying it.
	if not fen or not valid_fen(fen, game["board_size"]):
		return
	if previous_fen and not valid_fen(previous_fen, game["board_size"]):
		return
	if body and not mochi.text.valid(body, "line"):
		body = ""
	# The move is the sender's own, so the position it leaves has the OTHER
	# side to play. Judged on the payload alone: a gate on our stored turn
	# would refuse every later move once one snapshot had been refused.
	if fen.split(" ")[1] == ("b" if game["black"] == sender else "w"):
		return
	if not textual(sgf) or len(sgf) > 10000:
		return

	for count in [e.content("captures_black"), e.content("captures_white")]:
		if count == None or count == "":
			continue
		if not mochi.text.valid(str(count), "integer"):
			return
		if int(count) < 0 or int(count) > 361:
			return

	# Apply atomically, ordered by the sender's revision: a concurrent local move
	# must not be erased, and revision orders a legitimately recurring position
	# where FEN ancestry cannot.
	go_ensure_commit_hook()
	now = mochi.time.now()
	if game_apply(GAME, e, game, now) == None:
		return

	created = event_created(e, now)
	if created == None:
		created = now

	name = player_name(game, sender)
	marker = "pass" if passed else ""

	# Our own id: the version tuple has already refused a redelivery, and an id
	# the peer chose could name a row we hold, leaving an applied move with no
	# row, no frame and no notification.
	id = mochi.uid()
	mochi.db.execute("insert into messages ( id, game, member, name, body, type, event, created ) values ( ?, ?, ?, ?, ?, 'move', ?, ? )", id, game["id"], sender, name, body, marker, created)

	# go_commit_hook fires the websocket from the row; the inbound score extras
	# are not stored and the frontend does not consume them.
	mochi.db.commit.fire("messages", "insert", id)
	if passed:
		text = mochi.app.label("notifications.body.passed", name=name)
	else:
		text = mochi.app.label("notifications.body.played_move", name=name, move=body)
	notify("activity", game["id"], mochi.app.label("notifications.title.move"), text, "/go/" + game["id"], event_id="move:" + id, name=name)

# Received a peer's dominating state after they rejected one of ours
def event_sync(e):
	game_sync(GAME, e)

# Received a chat message event
def event_message(e):
	chat_receive(GAME, e)

# Received a resign event
def event_resign(e):
	game_resigned(GAME, e)

# Received a draw offer event
def event_draw_offer(e):
	draw_offered(GAME, e)

# Received a draw accept event
def event_draw_accept(e):
	draw_accepted(GAME, e)

# Received a draw decline event
def event_draw_decline(e):
	draw_declined(GAME, e)

def score_figure(value):
	"""(valid, figure): a peer's score figure as a number, or None for none ("" on the wire). Bounded before float(), which raises on a digit string past the float range."""
	if value == None or value == "":
		return True, None
	text = str(value)
	if len(text) > SCORE_LENGTH or not mochi.text.valid(text, "numeric"):
		return False, None
	return True, float(text)

def score_bound(e, game):
	"""Whether a score acceptance is one its own frame allows: one that keeps the game in scoring is the sender's own, and one that ends it clears scoring and declares exactly the outcome its own figures give.

	Judged on the frame alone, never on our stored row: an acceptance can overtake the pass that made its proposal, and refusing it then would strand this replica behind the sender for good, since our reconcile from the lower state is dropped there. A modified client can still declare a result, as it can through a move; the games' trust model accepts that."""
	status = e.content("status")
	if status == "scoring":
		return e.content("scoring") == e.header("from")
	if status not in GAME_TERMINAL or e.content("scoring") != "":
		return False
	valid_black, black = score_figure(e.content("score_black"))
	valid_white, white = score_figure(e.content("score_white"))
	if not valid_black or not valid_white:
		return False
	result, winner = score_result({"score_black": black, "score_white": white,
		"black": game["black"], "identity": game["identity"], "opponent": game["opponent"]})
	return status == result and e.content("winner") == (winner or "")

# Received a score-acceptance event. game_apply carries the whole agreed state,
# including the terminal status when this was the second acceptance, so there is
# nothing to re-derive here.
def event_score_accept(e):
	game = game_event(GAME, e)
	if not game:
		return
	sender = e.header("from")

	if not score_bound(e, game):
		return

	sender_name = player_name(game, sender)

	now = mochi.time.now()
	state = game_apply(GAME, e, game, now)
	if state == None:
		return

	agreed = state["status"] in GAME_TERMINAL
	event = "score_agreed" if agreed else "score_accept"
	# Our own label, in this viewer's language: the wire body is the actor's.
	body = mochi.app.label("notifications.body.score_agreed" if agreed else "notifications.body.score_accepted")
	duel_system(GAME, game, sender, sender_name, event, body, state, now)
	notify("activity", game["id"], mochi.app.label("notifications.title.go"), body, "/go/" + game["id"], event_id=event + ":" + game["id"], name=sender_name)

# Received a resume-play event: the opponent disagreed with the proposed score.
def event_score_resume(e):
	game = game_event(GAME, e)
	if not game:
		return
	sender = e.header("from")

	sender_name = player_name(game, sender)
	body = mochi.app.label("notifications.body.score_resumed")

	now = mochi.time.now()
	state = game_apply(GAME, e, game, now)
	if state == None:
		return

	duel_system(GAME, game, sender, sender_name, "score_resume", body, state, now)
	notify("activity", game["id"], mochi.app.label("notifications.title.go"), body, "/go/" + game["id"], event_id="score_resume:" + game["id"], name=sender_name)
