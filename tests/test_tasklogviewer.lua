-- Task log viewer tool (Tools/taskLogViewer.lua + F3K_TRAINING/tasklogview.lua): scoring and parsing like the online TaskLog page
local helper = require("tests.test_helper")

EVT_VIRTUAL_NEXT, EVT_VIRTUAL_PREV, EVT_VIRTUAL_ENTER, EVT_VIRTUAL_EXIT = 101, 102, 103, 104

-- Same as on the radio: no 'table' library
local function load_file(path)
  local env = setmetatable({}, { __index = function(_, k) if k ~= "table" then return _G[k] end end })
  return assert(loadfile(path, "t", env))()
end
local function load_tool() return load_file("./Tools/taskLogViewer.lua") end
local function load_view() return load_file("./F3K_TRAINING/tasklogview.lua") end

local real_io = io
local function install_sd(files)
  io = {
    open = function(path) if files[path] then return { path = path, pos = 1 } end end,
    read = function(f, n)
      local s = files[f.path]:sub(f.pos, f.pos + n - 1)
      f.pos = f.pos + #s
      return s
    end,
    close = function() end
  }
end

local SAMPLE = "Date;Time;Task;Window;Status;Heights;Flights\n" ..
  "2026-11-21;01:22:37;Best Flight;600;STOP;0 0 0;Level_2|20261121011054|1/3;3;198\n" ..
  "2026-11-21;15:09:10;Best Flight;600;END;0 0 0 0;;135;154;132;140\n" ..
  "2026-11-21;15:20:54;Last two;600;STOP;0 0 0 0;;143;121;131;146\n"

local function test_score()
  print("- Testing task log viewer scoring")
  local tool = load_view()
  helper.assert_eq(tool.score("Ladder", 600, { 40, 40, 70 }).norm, 248, "Ladder: flight i up to target i")
  local p = tool.score("1234", 600, { 100, 250, 50 })
  helper.assert_eq(p.norm, 650, "1234: sorted flights vs sorted targets")
  helper.assert_eq(p.credit[2], 240, "1234: longest flight capped at 4 min")
  helper.assert_eq(tool.score("Last two", 420, { 200, 200 }).norm, 1000, "Last two 7 min: 3 min cap")
  local b = tool.score("5x2", 600, { 130, 50, 120, 90, 125, 10, 60 })
  helper.assert_eq(b.score, 120 + 120 + 120 + 90 + 60, "5x2: best five, capped at 2 min")
  helper.assert_eq(b.credit[6], nil, "5x2: shortest flight not counted")
  helper.assert_eq(tool.score("Free Flight", 0, { 100 }), nil, "Free Flight: no target")
  helper.assert_eq(tool.score("Poker", 600, { 100 }), nil, "Poker: not scored")
end

local function test_parse()
  print("- Testing task log viewer parsing")
  local tool = load_view()
  local s = tool.parse(SAMPLE)
  helper.assert_eq(#s, 3, "Three sessions")
  helper.assert_eq(s[1].path, "Level_2 1/3", "Path column read")
  helper.assert_eq(s[1].res.norm, 331, "Best flight 198 s of 599")
  helper.assert_eq(s[2].res.norm, 257, "Best flight 154 s of 599")
  helper.assert_eq(#s[2].flights, 4, "Heights not read as flights")
  helper.assert_eq(s[3].res.norm, 577, "Last two: 131 + 146 of 480")
  helper.assert_eq(s[3].res.credit[1], nil, "Last two: first flight not counted")

  local old = tool.parse("Date;Time;Task;Window;Status;Flights\r\n2026-11-04;15:32:10;Last Flight;600;END;95;72;110\r\nbad line\r\n")
  helper.assert_eq(#old, 1, "Old format: bad line skipped")
  helper.assert_eq(old[1].res.norm, 367, "Old format: last flight 110 s of 300")
end

local function test_ui()
  print("- Testing task log viewer UI (EdgeTX dir)")
  local folder = "/SCRIPTS/F3K_TRAINING/TasksLog/"
  install_sd({ [folder .. "20261121.csv"] = SAMPLE, [folder .. "20261104.csv"] = "" })
  dir = function() local l, i = { "README.txt", "20261104.csv", "20261121.csv" }, 0 return function() i = i + 1 return l[i] end end
  local tool = load_tool()
  tool.init()
  tool.run(0)
  helper.assert_eq(mock_env.getDrawings()[2].text, "2026-11-21", "Newest file first")
  tool.run(EVT_VIRTUAL_ENTER)
  local found = false
  for _, d in ipairs(mock_env.getDrawings()) do
    if d.text == "257" then found = true end
    helper.assert_eq(d.x < LCD_W, true, "Draws inside the screen")
  end
  helper.assert_eq(found, true, "Task score shown")
  for _ = 1, 20 do tool.run(EVT_VIRTUAL_NEXT) end
  helper.assert_eq(tool.run(EVT_VIRTUAL_EXIT), 0, "EXIT from a file goes back to the list")
  helper.assert_eq(tool.run(EVT_VIRTUAL_EXIT), 1, "EXIT from the list quits")
  dir = nil

  print("- Testing task log viewer UI (OpenTX probe)")
  install_sd({ ["/WIDGETS/F3K_TRAINING/TasksLog/20261020.csv"] = SAMPLE })
  tool = load_tool()
  tool.init()
  tool.run(0)
  helper.assert_eq(mock_env.getDrawings()[2].text, "2026-10-20", "File of the previous month found")

  install_sd({})
  tool = load_tool()
  tool.init()
  helper.assert_eq(tool.run(0), 0, "No files: error screen stays")
  helper.assert_eq(tool.run(EVT_VIRTUAL_EXIT), 1, "No files: EXIT quits")
  io = real_io
end

test_score()
test_parse()
test_ui()
