local XmlParser = require('maven.vendor.xml2lua.XmlParser')
local TreeHandler = require('maven.vendor.xml2lua.TreeHandler')
local FileUtils = require('maven.utils.fs')

---@class Pom
---@field group_id? string
---@field artifact_id string
---@field version? string
---@field name? string
---@field module_paths string[]

---@class PomParser
local PomParser = {}

---Get the text of a tag. The xml parser returns a table instead of a string when the tag is
---empty (`<name/>`), has attributes or contains comments
---@param value? string|table
---@return string|nil
local function parse_text(value)
    if type(value) == 'table' then
        local texts = {}
        for _, item in ipairs(value) do
            if type(item) == 'string' then
                table.insert(texts, item)
            end
        end
        value = table.concat(texts)
    end
    return value ~= '' and value or nil
end

---Parse the modules paths
---@return string[]
local function parse_modules_paths(_xml)
    local modules = {}
    if _xml.project.modules then
        if vim.islist(_xml.project.modules.module) then
            for _, item in ipairs(_xml.project.modules.module) do
                table.insert(modules, item)
            end
        else
            table.insert(modules, _xml.project.modules.module)
        end
    end
    return modules
end

---Parse the pom xml content
---@return Pom
function PomParser.parse(pom_xml_content)
    local xml_handler = TreeHandler:new()
    local xml_parser = XmlParser.new(xml_handler, {})
    xml_parser:parse(pom_xml_content)
    local _xml = xml_handler.root
    assert(_xml.project, 'Tag <project> not found on pom file')
    return {
        group_id = parse_text(_xml.project.groupId),
        artifact_id = assert(
            parse_text(_xml.project.artifactId),
            'Tag <artifactId> not found on pom file'
        ),
        version = parse_text(_xml.project.version),
        name = parse_text(_xml.project.name),
        module_paths = parse_modules_paths(_xml),
    }
end

---Parse the pom xml file
---@return Pom
function PomParser.parse_file(pom_xml_path)
    local _xml_content = FileUtils.read(pom_xml_path)
    return PomParser.parse(_xml_content)
end

return PomParser
