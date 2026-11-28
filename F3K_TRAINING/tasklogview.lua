--[[
	F3K Training

	tasklogview.lua
	Reads and scores a TasksLog/yyyyMMdd.csv file for the F3K Log tool (Tools/taskLogViewer.lua).
	Kept out of the tool and loaded only when a file is opened, so the radio compiles two small files
	instead of one big one (compiling it all at once ran out of Lua memory).
	Same scoring rules as the online TaskLog page (f3k-tasklog.js on rcglideranalytics.com).
	No 'table' library on the radio: sorting and concatenation by hand.
--]]

-- last / first / best: n flights count, each capped at cap; ladder: flight i counts up to targets[i];
-- poker: best flights sorted, matched to targets sorted (1234). Free Flight, Poker: no target
local RULES = {
	[ 'last flight' ] = { kind = 'last', n = 1, cap = 300 },
	[ 'last three' ] = { kind = 'last', n = 3, cap = 180 },
	[ 'auld' ] = { kind = 'first', n = 5, cap = 180 },
	[ 'two flights' ] = { kind = 'first', n = 2, cap = 300 },
	[ 'one flight' ] = { kind = 'first', n = 1, cap = 599 },
	[ 'qt practice' ] = { kind = 'first', n = 13, cap = 45 },
	[ '3oo6' ] = { kind = 'best', n = 3, cap = 180 },
	[ '5x2' ] = { kind = 'best', n = 5, cap = 120 },
	[ 'best three' ] = { kind = 'best', n = 3, cap = 200 },
	[ 'best flight' ] = { kind = 'best', n = 1, cap = 599 },
	[ 'big ladder' ] = { kind = 'ladder', targets = { 60, 90, 120, 150, 180 } },
	[ 'huge ladder' ] = { kind = 'ladder', targets = { 180, 300, 420 } },
	[ 'ladder' ] = { kind = 'ladder', targets = { 30, 45, 60, 75, 90, 105, 120 } },
	[ '1234' ] = { kind = 'poker', targets = { 240, 180, 120, 60 } }
}

local function rule( name, win )
	name = string.lower( name )
	if name == 'last two' then
		return { kind = 'last', n = 2, cap = win == 420 and 180 or 240 }
	end
	return RULES[ name ]
end

-- NB: no "return math.x( ... )" / closures passing C functions here: on the radio Lua a tail call
-- to a C (light) function returned the function itself ("compare number with lightfunction")
local function round( x )
	local v = math.floor( x + 0.5 )
	return v
end

-- Indexes of the n flights longest once capped at cap (nil = no cap), ties to the earlier flight
local function pick( f, n, cap )
	local out, used = {}, {}
	for k = 1, math.min( n, #f ) do
		local best, bestV
		for i = 1, #f do
			local v = f[ i ]
			if cap and v > cap then v = cap end
			if not used[ i ] and ( not best or v > bestV ) then best, bestV = i, v end
		end
		used[ best ] = true
		out[ k ] = best
	end
	return out
end

-- Returns { credit = { per flight, nil = not counted }, score, max, norm } ; nil when the task has no target
local function score( task, win, f )
	local r = rule( task, win )
	if not r then return nil end
	local targets = {}	-- targets[ i ] = cap of flight i when it counts
	if r.kind == 'last' then
		for i = math.max( 1, #f - r.n + 1 ), #f do targets[ i ] = r.cap end
	elseif r.kind == 'first' then
		for i = 1, math.min( r.n, #f ) do targets[ i ] = r.cap end
	elseif r.kind == 'best' then
		local idx = pick( f, r.n, r.cap )
		for k = 1, #idx do targets[ idx[ k ] ] = r.cap end
	elseif r.kind == 'ladder' then
		for i = 1, math.min( #r.targets, #f ) do targets[ i ] = r.targets[ i ] end
	else
		local idx = pick( f, #r.targets, nil )
		for k = 1, #idx do targets[ idx[ k ] ] = r.targets[ k ] end
	end
	local max = r.n and r.n * r.cap or 0
	for i = 1, r.targets and #r.targets or 0 do max = max + r.targets[ i ] end
	local credit, tot = {}, 0
	for i = 1, #f do
		if targets[ i ] then
			credit[ i ] = math.min( f[ i ], targets[ i ] )
			tot = tot + credit[ i ]
		end
	end
	return { credit = credit, score = round( tot ), max = max, norm = round( tot / max * 1000 ) }
end

-- Date;Time;Task;Window;Status;Flights...  /  ...;Heights;Flights...  /  ...;Heights;Path;Flights...
local PATH_PATTERN = '^([^|]+)|(' .. string.rep( '%d', 14 ) .. ')|(%d+)/(%d+)$'

-- One CSV line: returns the session { time, task, window, status, flights, path, res } or nil.
-- hdr keeps what the file header says (Heights / Path columns) between the lines
local function parseLine( line, hdr )
	line = string.match( line, '^%s*(.-)%s*$' )
	if string.find( line, '^[Dd]ate;' ) then
		hdr.heights = string.find( line, ';Heights;' ) ~= nil
		hdr.path = string.find( line, ';Path;' ) ~= nil
		return nil
	end
	local c = {}
	for v in string.gmatch( line .. ';', '([^;]*);' ) do c[ #c + 1 ] = v end
	local status = string.upper( c[ 5 ] or '' )
	local okTime = c[ 2 ] and ( string.find( c[ 2 ], '^%d%d?:%d%d$' ) or string.find( c[ 2 ], '^%d%d?:%d%d:%d%d$' ) )
	if #c < 5 or not string.find( c[ 1 ], '^%d%d%d%d%-%d%d%-%d%d$' ) or not okTime or ( status ~= 'END' and status ~= 'STOP' ) then
		return nil
	end
	-- the radio appends new-format lines to old-header files: an empty or spaced 6th cell means Heights
	local hasHeights = hdr.heights or c[ 6 ] == '' or ( c[ 6 ] ~= nil and string.find( c[ 6 ], ' ' ) ~= nil )
	local hasPath = hasHeights and ( hdr.path or c[ 7 ] == '' or ( c[ 7 ] ~= nil and string.find( c[ 7 ], PATH_PATTERN ) ~= nil ) )
	local flights = {}
	for i = hasHeights and ( hasPath and 8 or 7 ) or 6, #c do
		local v = tonumber( c[ i ] )
		if v and v >= 0 then flights[ #flights + 1 ] = v end
	end
	local s = { time = c[ 2 ], task = c[ 3 ], window = tonumber( c[ 4 ] ) or 0, status = status, flights = flights }
	if hasPath and c[ 7 ] then
		local name, _, index, total = string.match( c[ 7 ], PATH_PATTERN )
		if name then s.path = name .. ' ' .. index .. '/' .. total end
	end
	s.res = score( s.task, s.window, flights )
	return s
end

-- Whole text to sessions (used by the tests; the tool streams the file with load)
local function parse( text )
	local out, hdr = {}, {}
	for line in string.gmatch( text, '[^\r\n]+' ) do
		out[ #out + 1 ] = parseLine( line, hdr )
	end
	return out
end

local function mmss( t )
	t = round( t )
	local s = string.format( '%d:%02d', math.floor( t / 60 ), t % 60 )
	return s
end

-- Text rows of one session: { left, right, inv }
local function addRows( rows, s )
	local r = s.res
	rows[ #rows + 1 ] = { left = string.sub( s.time, 1, 5 ) .. ' ' .. s.task, right = r and tostring( r.norm ) or '--', inv = true }
	if s.status == 'STOP' or s.path then
		rows[ #rows + 1 ] = { left = ( s.status == 'STOP' and 'STOP ' or '' ) .. ( s.path or '' ) }
	end
	for i = 1, #s.flights do
		local c = r and r.credit[ i ]
		rows[ #rows + 1 ] = {
			left = string.format( '%2d  %s', i, mmss( s.flights[ i ] ) ),
			right = r and ( c and tostring( round( c / r.max * 1000 ) ) or '-' ) or ''
		}
	end
end

-- Reads the file line by line (never the whole text in memory) and returns the rows to show
local function load( path )
	local rows, hdr, buf = {}, {}, ''
	local f = io.open( path, 'r' )
	while f do
		local chunk = io.read( f, 256 )
		local done = not chunk or #chunk == 0
		buf = buf .. ( done and '\n' or chunk )
		local e = string.find( buf, '\n', 1, true )
		while e do
			local s = parseLine( string.sub( buf, 1, e - 1 ), hdr )
			if s then addRows( rows, s ) end
			buf = string.sub( buf, e + 1 )
			e = string.find( buf, '\n', 1, true )
		end
		if done then
			io.close( f )
			f = nil
		end
	end
	if #rows == 0 then rows[ 1 ] = { left = 'No task in this file' } end
	return rows
end

return { load = load, parse = parse, score = score }
