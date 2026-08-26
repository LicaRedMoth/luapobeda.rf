-- Статический рендерер .lhp для луапобеда.рф
--
-- Оригинал исполнял .lhp на сервере: бинарник на Zig (lua-home-page) держал
-- FastCGI, внутри жил Lua 5.4. На Cloudflare Workers такого нет, но весь Lua
-- на странице детерминированный, поэтому шаблоны прогоняются один раз здесь,
-- а в прод уезжает готовый HTML/CSS. Внешне результат тот же.

local SRC, OUT = "src", "public"

-- В оригинале время брали из luasocket. Ставим заглушку с тем же интерфейсом.
-- os.clock() добавляет доли секунды: год считается от os.time(), а разница
-- двух вызовов даёт правдоподобное время генерации для подвала.
local socket_stub = { gettime = function() return os.time() + os.clock() end }
package.preload["socket"] = function() return socket_stub end

-- trivia.lhp требует inspect (он лежал в lua-home-page/test_backend), но
-- результат нигде не используется. Отдаём пустышку, чтобы require не падал.
package.preload["inspect"] = function()
    return setmetatable({}, { __call = function(_, v) return tostring(v) end })
end

package.path = SRC .. "/?.lua;" .. package.path

--- Исполняет один <?lua ?>-блок, собирая всё, что тот напечатал.
--- @param code string тело блока
--- @param env table окружение, общее для всех блоков файла
--- @return string вывод блока
local function run_block(code, env)
    local buf = {}
    env.print = function(...)
        local parts = {}
        for i = 1, select("#", ...) do
            parts[#parts + 1] = tostring((select(i, ...)))
        end
        buf[#buf + 1] = table.concat(parts, "\t") .. "\n"
    end

    local chunk, err = load(code, "lhp-block", "t", env)
    if not chunk then error("не компилируется: " .. err, 0) end
    local ok, run_err = pcall(chunk)
    if not ok then error("падает при исполнении: " .. tostring(run_err), 0) end

    return table.concat(buf)
end

--- Заменяет каждый <?lua ?>-блок на его вывод.
--- @param text string исходный шаблон
--- @return string
local function render(text)
    -- setHeader звал rainbow.css.lhp, чтобы отдать text/css. На статике
    -- content-type определяет Cloudflare по расширению, так что это no-op.
    local env = setmetatable({ setHeader = function() end }, { __index = _G })

    return (text:gsub("<%?lua(.-)%?>", function(code)
        return (run_block(code, env):gsub("%%", "%%%%"))
    end))
end

local function read(path)
    local f = assert(io.open(path, "rb"))
    local data = f:read("a")
    f:close()
    return data
end

local function write(path, data)
    assert(os.execute("mkdir -p '" .. path:match("(.*)/") .. "'"))
    local f = assert(io.open(path, "wb"))
    f:write(data)
    f:close()
    print(("  %-34s %7d B"):format(path, #data))
end

-- Оригинал отдавал стили по /rainbow.css.lhp. Браузеры отказываются применять
-- таблицу стилей с чужим MIME, а .lhp Cloudflare как text/css не отдаст,
-- поэтому файл переезжает под обычное расширение. URL стилей не виден.
local RAINBOW = "/static/css/rainbow.css"

print("рендерю шаблоны:")
os.execute("rm -rf '" .. OUT .. "'")

-- trivia.lhp остаётся по своему URL: каталог с index.html внутри отдаётся
-- как /trivia.lhp с правильным text/html, ссылка со главной не меняется.
write(OUT .. "/index.html",
    render(read(SRC .. "/index.lhp")):gsub("/rainbow%.css%.lhp", RAINBOW))
write(OUT .. "/trivia.lhp/index.html", render(read(SRC .. "/trivia.lhp")))
write(OUT .. RAINBOW, render(read(SRC .. "/rainbow.css.lhp")))

assert(os.execute("mkdir -p '" .. OUT .. "/static' && cp -r '" .. SRC .. "/static/.' '" .. OUT .. "/static/'"))
print("статика скопирована")

