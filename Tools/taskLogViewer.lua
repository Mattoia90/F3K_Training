local toolName = "TNS|F3K Log|TNE"
--[[
	F3K Training - task log viewer
	Copy to SCRIPTS/TOOLS and start "F3K Log" from the radio Tools menu.

	Lists the TasksLog/yyyyMMdd.csv files written by tasklog.lua, and for the chosen file shows every task
	with its score normalized to 1000 of the maximum obtainable, and the points of each flight.
	Reading and scoring are in F3K_TRAINING/tasklogview.lua, loaded only when a file is opened (radio memory).
--]]

local FOLDERS = { '/SCRIPTS/F3K_TRAINING/', '/WIDGETS/F3K_TRAINING/' }

local DAYS = { 31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31 }

-- OpenTX has no dir(): probe the names of the last days, newest first
-- shortcut: OpenTX sees only the last 90 days, upgrade if older logs are needed
local function probeFiles( folder )
	local d = getDateTime()
	local y, m, day = d.year, d.mon, d.day
	local out = {}
	for _ = 1, 90 do
		local name = string.format( '%04d%02d%02d.csv', y, m, day )
		local f = io.open( folder .. name, 'r' )
		if f then
			io.close( f )
			out[ #out + 1 ] = name
		end
		day = day - 1
		if day == 0 then
			m = m - 1
			if m == 0 then m, y = 12, y - 1 end
			day = DAYS[ m ] + ( ( m == 2 and y % 4 == 0 ) and 1 or 0 )
		end
	end
	return out
end

-- dir() is EdgeTX only; the folder is passed without the trailing '/'. Sorted newest first
local function scanFiles( folder )
	if not dir then return probeFiles( folder ) end
	local out = {}
	pcall( function()
		for f in dir( string.sub( folder, 1, -2 ) ) do
			if string.find( f, '^%d%d%d%d%d%d%d%d%.[Cc][Ss][Vv]$' ) then
				local i = #out
				while i > 0 and out[ i ] < f do
					out[ i + 1 ] = out[ i ]
					i = i - 1
				end
				out[ i + 1 ] = f
			end
		end
	end )
	return out
end

local function dateOf( name )
	return string.sub( name, 1, 4 ) .. '-' .. string.sub( name, 5, 6 ) .. '-' .. string.sub( name, 7, 8 )
end

-- >>> UI <<< --
local st = {}	-- base, files, sel, top, rows (nil = file list), title, err

local function init()
	st = { sel = 1, top = 1 }
	for _, base in ipairs( FOLDERS ) do
		st.files = scanFiles( base .. 'TasksLog/' )
		if #st.files > 0 then
			st.base = base
			break
		end
	end
	if not st.base then st.err = 'No log files in TasksLog' end
end

local function open( name )
	st.rows = dofile( st.base .. 'tasklogview.lua' ).load( st.base .. 'TasksLog/' .. name )
	st.title = dateOf( name )
	st.top = 1
	collectgarbage()
end

local function draw()
	lcd.clear()
	local big = LCD_W >= 320		-- color radios
	local lh = big and 20 or 8
	local vx = LCD_W - ( big and 60 or 24 )
	local visible = math.floor( ( ( LCD_H or 64 ) - lh ) / lh )

	lcd.drawText( 1, 0, st.rows and st.title .. ' (pts/1000)' or 'F3K Log', INVERS )
	if st.err then
		lcd.drawText( 1, lh + 2, st.err )
		lcd.drawText( 1, 2 * lh + 2, 'EXIT to quit' )
		return
	end

	if st.rows then
		st.top = math.max( 1, math.min( st.top, #st.rows - visible + 1 ) )
		for i = st.top, math.min( #st.rows, st.top + visible - 1 ) do
			local y, row = lh * ( i - st.top + 1 ), st.rows[ i ]
			lcd.drawText( 1, y, row.left, row.inv and INVERS or 0 )
			if row.right then lcd.drawText( vx, y, row.right, row.inv and INVERS or 0 ) end
		end
		return
	end

	if st.sel < st.top then st.top = st.sel end
	if st.sel >= st.top + visible then st.top = st.sel - visible + 1 end
	for i = st.top, math.min( #st.files, st.top + visible - 1 ) do
		lcd.drawText( 1, lh * ( i - st.top + 1 ), dateOf( st.files[ i ] ), i == st.sel and INVERS or 0 )
	end
end

local function is( event, a, b, c, d )
	return event ~= nil and event ~= 0 and ( event == a or event == b or event == c or event == d )
end

local function run( event )
	local NEXT = is( event, EVT_VIRTUAL_NEXT, EVT_ROT_RIGHT, EVT_PLUS_BREAK, EVT_PLUS_REPT )
	local PREV = is( event, EVT_VIRTUAL_PREV, EVT_ROT_LEFT, EVT_MINUS_BREAK, EVT_MINUS_REPT )
	local ENTER = is( event, EVT_VIRTUAL_ENTER, EVT_ENTER_BREAK )
	local EXIT = is( event, EVT_VIRTUAL_EXIT, EVT_EXIT_BREAK )
	local step = NEXT and 1 or ( PREV and -1 or 0 )

	if st.err then
		draw()
		return EXIT and 1 or 0
	end

	if st.rows then
		if EXIT then
			st.rows = nil		-- back to the file list
			st.top = 1
			collectgarbage()
		else
			st.top = st.top + step
		end
	elseif EXIT then
		return 1
	elseif ENTER then
		open( st.files[ st.sel ] )
	else
		st.sel = math.max( 1, math.min( #st.files, st.sel + step ) )
	end

	draw()
	return 0
end

return { init = init, run = run }
