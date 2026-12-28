#!/usr/bin/env lua

local argparse = require("argparse")
local json = require("cjson")
local http = require("socket.http")
local https = require("ssl.https")
local ltn12 = require("ltn12")
local url = require("socket.url")
local lfs_ok, lfs = pcall(require, "lfs")

local VERSION = "1.0.0"
local BASE = "https://api005.dnshe.com/index.php?m=domain_hub"

local HOME = os.getenv("HOME") or "."
local CONFIG_DIR = HOME .. "/.config/dnshe-tool"
local CONFIG_FILE = CONFIG_DIR .. "/config.json"

-- =========================================================
-- CONFIGURATION
-- =========================================================

local function mkdir(path)
    if lfs_ok then
        lfs.mkdir(path)
    else
        os.execute("mkdir -p " .. string.format("%q", path))
    end
    os.execute("chmod 700 " .. string.format("%q", path))
end

local function load_config()
    local file = io.open(CONFIG_FILE, "r")
    if not file then return {} end

    local content = file:read("*a")
    file:close()

    local ok, result = pcall(json.decode, content)
    if ok and type(result) == "table" then
        return result
    end

    return {}
end

local function save_config(data)
    mkdir(CONFIG_DIR)

    local file = assert(io.open(CONFIG_FILE, "w"))
    file:write(json.encode(data))
    file:close()

    os.execute("chmod 600 " .. string.format("%q", CONFIG_FILE))
end

local function get_config()
    return load_config()
end

local function prompt(question)
    io.write(question)
    io.flush()
    return io.read("*l") or ""
end

local function credentials()
    local config = get_config()

    local key = os.getenv("DNSHE_API_KEY") or config.apiKey
    local secret = os.getenv("DNSHE_API_SECRET") or config.apiSecret

    if not key or not secret then
        error("Not logged in. Run: dnshe-tool auth login")
    end

    return {
        ["X-API-Key"] = key,
        ["X-API-Secret"] = secret
    }
end

-- =========================================================
-- JSON
-- =========================================================

local function parse_data(value)
    if not value or value == "" then return nil end

    local ok, result = pcall(json.decode, value)

    if not ok then
        error("--data must contain valid JSON")
    end

    return result
end

local function print_json(data)
    if type(data) == "table" then
        print(json.encode(data))
    else
        print(tostring(data))
    end
end

-- =========================================================
-- HTTP API
-- =========================================================

local function api(endpoint, action, options)
    options = options or {}

    local method = options.method or "GET"
    local params = options.params or {}
    local body = options.body
    local auth = options.auth ~= false
    local headers = options.headers or {}

    local query = {
        "endpoint=" .. url.escape(endpoint)
    }

    if action then
        query[#query + 1] = "action=" .. url.escape(action)
    end

    for key, value in pairs(params) do
        if value ~= nil then
            query[#query + 1] =
                url.escape(key) .. "=" .. url.escape(tostring(value))
        end
    end

    local request_url = BASE .. "&" .. table.concat(query, "&")

    local request_headers = {
        ["Accept"] = "application/json",
        ["User-Agent"] = "dnshe-tool/" .. VERSION
    }

    if auth then
        for key, value in pairs(credentials()) do
            request_headers[key] = value
        end
    end

    for key, value in pairs(headers) do
        request_headers[key] = value
    end

    local request_body

    if body ~= nil then
        request_body = json.encode(body)
        request_headers["Content-Type"] = "application/json"
        request_headers["Content-Length"] = #request_body
    end

    local response = {}

    local transport = request_url:match("^https://") and https or http

    local ok, status, response_headers, status_line =
        transport.request({
            url = request_url,
            method = method,
            headers = request_headers,
            source = request_body and ltn12.source.string(request_body) or nil,
            sink = ltn12.sink.table(response),
            redirect = false
        })

    if not ok then
        error("HTTP request failed: " .. tostring(status))
    end

    local response_text = table.concat(response)

    local decoded_ok, result = pcall(json.decode, response_text)

    if not decoded_ok then
        result = response_text
    end

    local status_code = tonumber(status)

    if not status_code or status_code < 200 or status_code >= 300 then
        error("HTTP " .. tostring(status) .. ": " .. response_text)
    end

    print_json(result)

    return result
end

local function data_or_prompt(value, questions)
    local body = parse_data(value)
    if body then return body end

    body = {}

    for _, item in ipairs(questions) do
        local value = prompt(item[2])

        if item[3] == "number" then
            value = tonumber(value) or item[4]
        end

        body[item[1]] = value
    end

    return body
end

local function confirm(question)
    local answer = prompt(question .. " (yes/no): ")
    return answer:lower() == "yes"
end

local function require_value(value, message)
    if not value or value == "" then
        error(message)
    end
    return value
end

-- =========================================================
-- COMMAND LINE PARSER
-- =========================================================

local parser = argparse("dnshe-tool", "DNSHE Domain Hub API CLI")
parser:flag("-v --version", "Show version"):action(function() print(VERSION); os.exit(0) end)
parser:description("DNSHE Domain Hub API CLI")

parser:command_target("command")

local function group(name, description, target)
    local cmd = parser:command(name, description)
    cmd:command_target(target)
    return cmd
end

local function leaf(parent, name, description, callback)
    local cmd = parent:command(name, description)
    cmd:action(function(args)
        callback(args)
    end)
    return cmd
end

-- =========================================================
-- AUTH
-- =========================================================

local auth = group("auth", "Authentication", "auth_command")

leaf(auth, "login", "Save DNSHE API credentials", function()
    local api_key = os.getenv("DNSHE_API_KEY") or
        prompt("DNSHE API Key: ")

    local api_secret = os.getenv("DNSHE_API_SECRET") or
        prompt("DNSHE API Secret: ")

    local ddns_token = os.getenv("DNSHE_DDNS_TOKEN") or
        prompt("DNSHE DDNS Token (optional): ")

    require_value(api_key, "API key is required.")
    require_value(api_secret, "API secret is required.")

    save_config({
        apiKey = api_key,
        apiSecret = api_secret,
        ddnsToken = ddns_token
    })

    print("DNSHE credentials saved.")
end)

leaf(auth, "status", "Show authentication status", function()
    local config = get_config()

    print("DNSHE Authentication")
    print("API Key: " ..
        ((os.getenv("DNSHE_API_KEY") or config.apiKey) and
        "Configured" or "Missing"))

    print("API Secret: " ..
        ((os.getenv("DNSHE_API_SECRET") or config.apiSecret) and
        "Configured" or "Missing"))

    print("DDNS Token: " ..
        ((os.getenv("DNSHE_DDNS_TOKEN") or config.ddnsToken) and
        "Configured" or "Missing"))
end)

leaf(auth, "logout", "Remove saved credentials", function()
    os.remove(CONFIG_FILE)
    print("Logged out. Saved credentials removed.")
end)

-- =========================================================
-- DOMAINS
-- =========================================================

local domains = group("domains", "Manage subdomains", "domains_command")

local list = leaf(domains, "list", "List subdomains", function(o)
    api("subdomains", "list", {
        params = {
            search = o.search,
            rootdomain = o.rootdomain,
            status = o.status,
            sort_by = o.sort_by,
            sort_dir = o.sort_dir,
            per_page = o.per_page,
            cursor_id = o.cursor_id,
            fields = o.fields
        }
    })
end)

list:option("--search <value>")
list:option("--rootdomain <value>")
list:option("--status <value>")
list:option("--sort-by <value>")
list:option("--sort-dir <value>")
list:option("--per-page <number>")
list:option("--cursor-id <number>")
list:option("--fields <value>")

local create = leaf(domains, "create", "Register a subdomain", function(o)
    local subdomain = o.subdomain or prompt("Subdomain: ")
    local domain = o.domain or prompt("Root domain: ")

    api("subdomains", "create", {
        method = "POST",
        body = {
            subdomain = subdomain,
            domain = domain
        }
    })
end)

create:option("--subdomain <name>")
create:option("--domain <domain>")

local get = leaf(domains, "get", "Get subdomain details and DNS records", function(o)
    api("subdomains", "get", {
        params = { subdomain_id = require_value(o.id, "--id is required") }
    })
end)
get:option("--id <id>"):args(1)

local renew = leaf(domains, "renew", "Renew a subdomain", function(o)
    api("subdomains", "renew", {
        method = "POST",
        body = { subdomain_id = o.id }
    })
end)
renew:option("--id <id>"):args(1)

local delete = leaf(domains, "delete", "Delete a subdomain", function(o)
    if not o.yes and not confirm("Delete subdomain " .. o.id .. "?") then
        return
    end

    api("subdomains", "delete", {
        method = "POST",
        body = { subdomain_id = o.id }
    })
end)
delete:option("--id <id>"):args(1)
delete:flag("--yes", "Skip confirmation")

-- =========================================================
-- DNS RECORDS
-- =========================================================

local dns = group("dns", "Manage DNS records", "dns_command")

local dns_list = leaf(dns, "list", "List DNS records", function(o)
    api("dns_records", "list", {
        params = { subdomain_id = o.id }
    })
end)
dns_list:option("--id <id>"):args(1)

local dns_create = leaf(dns, "create", "Create DNS record", function(o)
    local body = data_or_prompt(o.data, {
        {"subdomain_id", "Subdomain ID: "},
        {"type", "Record type (A/AAAA/CNAME/MX/TXT/NS/SRV/CAA): "},
        {"name", "Record name (@ for root): "},
        {"content", "Record content: "}
    })

    api("dns_records", "create", {
        method = "POST",
        body = body
    })
end)
dns_create:option("--data <json>")

local dns_update = leaf(dns, "update", "Modify DNS record", function(o)
    local body = data_or_prompt(o.data, {
        {"id", "Record ID: "},
        {"type", "Record type: "},
        {"content", "Record content: "},
        {"ttl", "TTL (default 600): ", "number", 600}
    })

    api("dns_records", "modify", {
        method = "POST",
        body = body
    })
end)
dns_update:option("--data <json>")

local dns_delete = leaf(dns, "delete", "Delete DNS record", function(o)
    local body

    if o.id then
        body = { id = o.id }
    elseif o.record_id then
        body = { record_id = o.record_id }
    else
        error("Provide --id or --record-id")
    end

    if not o.yes and not confirm("Delete this DNS record?") then
        return
    end

    api("dns_records", "delete", {
        method = "POST",
        body = body
    })
end)

dns_delete:option("--id <id>")
dns_delete:option("--record-id <id>")
dns_delete:flag("--yes", "Skip confirmation")

-- =========================================================
-- DDNS
-- =========================================================

local ddns = group("ddns", "Dynamic DNS", "ddns_command")

local ddns_update = leaf(ddns, "update", "Update dynamic IP", function(o)
    local config = get_config()
    local token = os.getenv("DNSHE_DDNS_TOKEN") or config.ddnsToken

    require_value(token, "Missing DNSHE DDNS token.")

    local headers

    if o.ip then
        headers = { ["X-DDNS-Token"] = token }
    else
        headers = { Authorization = "Bearer " .. token }
    end

    api("ddns", "update", {
        method = "POST",
        auth = false,
        headers = headers,
        body = o.ip and { ip = o.ip } or nil
    })
end)

ddns_update:option("--ip <address>")

-- =========================================================
-- API KEYS
-- =========================================================

local keys = group("keys", "Manage API keys", "keys_command")

leaf(keys, "list", "List API keys", function()
    api("keys", "list")
end)

local key_create = leaf(keys, "create", "Create API key", function(o)
    api("keys", "create", {
        method = "POST",
        body = {
            key_name = o.name or prompt("Key name: "),
            ip_whitelist = o.whitelist or ""
        }
    })
end)

key_create:option("--name <name>")
key_create:option("--whitelist <ip>")

local regenerate = leaf(keys, "regenerate", "Regenerate API key", function(o)
    api("keys", "regenerate", {
        method = "POST",
        body = { key_id = o.id }
    })
end)
regenerate:option("--id <id>"):args(1)

local key_delete = leaf(keys, "delete", "Delete API key", function(o)
    if not o.yes and not confirm("Delete API key?") then
        return
    end

    api("keys", "delete", {
        method = "POST",
        body = { key_id = o.id }
    })
end)
key_delete:option("--id <id>"):args(1)
key_delete:flag("--yes", "Skip confirmation")

-- =========================================================
-- DOMAIN GIFTS
-- =========================================================

local gifts = group("domain-gifts", "Domain gifts", "gifts_command")

leaf(gifts, "list", "List domain gifts", function()
    api("gifts", "list")
end)

local initiate = leaf(gifts, "initiate", "Initiate domain gift", function(o)
    api("gifts", "initiate", {
        method = "POST",
        body = { subdomain_id = o.id }
    })
end)
initiate:option("--id <id>"):args(1)

local accept = leaf(gifts, "accept", "Accept domain gift", function(o)
    local code = o.code or prompt("Gift code: ")

    api("gifts", "accept", {
        method = "POST",
        body = { code = code }
    })
end)
accept:option("--code <code>")

local cancel = leaf(gifts, "cancel", "Cancel domain gift", function(o)
    api("gifts", "cancel", {
        method = "POST",
        body = { gift_id = o.id }
    })
end)
cancel:option("--id <id>"):args(1)

-- =========================================================
-- QUOTA
-- =========================================================

local quota = parser:command("quota", "Show account quota")
quota:action(function()
    api("quota")
end)

-- =========================================================
-- WHOIS
-- =========================================================

local whois = parser:command("whois", "Public domain WHOIS lookup")

whois:option("--domain <domain>"):args(1)

whois:action(function(o)
    api("whois", nil, {
        auth = false,
        params = { domain = o.domain }
    })
end)

-- =========================================================
-- EXECUTION
-- =========================================================

local function main()
    local args = parser:parse()

    if args.command == nil then
        print(parser:get_help())
        return
    end
end

local ok, err = pcall(main)

if not ok then
    io.stderr:write("\nDNSHE Error: " .. tostring(err) .. "\n")
    os.exit(1)
end
