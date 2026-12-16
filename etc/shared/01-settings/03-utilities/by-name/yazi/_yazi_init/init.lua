-- Plugins that need a setup call ------------------------------------------

require("git"):setup() -- git status signs in the file list
require("starship"):setup() -- starship prompt in the header
require("folder-rules"):setup() -- Downloads newest first

-- Status bar ---------------------------------------------------------------

-- Symlink target of the hovered file. The file list itself no longer shows
-- "name -> target" (mgr.show_symlink = false in the module).
Status:children_add(function(self)
	local h = self._current.hovered
	if h and h.link_to then
		return " -> " .. tostring(h.link_to)
	else
		return ""
	end
end, 3300, Status.LEFT)

-- Owner and group of the hovered file.
Status:children_add(function()
	local h = cx.active.current.hovered
	if not h or ya.target_family() ~= "unix" then
		return ""
	end

	return ui.Line {
		ui.Span(ya.user_name(h.cha.uid) or tostring(h.cha.uid)):fg("magenta"),
		":",
		ui.Span(ya.group_name(h.cha.gid) or tostring(h.cha.gid)):fg("magenta"),
		" ",
	}
end, 500, Status.RIGHT)

-- Header -------------------------------------------------------------------

-- user@host, handy when the same Yazi runs on a server over SSH.
Header:children_add(function()
	if ya.target_family() ~= "unix" then
		return ""
	end
	return ui.Span(ya.user_name() .. "@" .. ya.host_name() .. ":"):style(th.mgr.cwd)
end, 500, Header.LEFT)
