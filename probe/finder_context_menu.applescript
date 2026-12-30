-- Usage: osascript finder_context_menu.applescript <folderPath> <itemName> [pressName]
-- Opens folderPath in Finder (list view), selects itemName, opens its context menu
-- via accessibility, dumps all visible menu item names, and optionally presses the
-- menu item whose name contains pressName.
on run argv
	set folderPath to item 1 of argv
	set itemName to item 2 of argv
	set pressName to ""
	if (count of argv) ≥ 3 then set pressName to item 3 of argv
	
	-- Create the file object OUTSIDE the tell block (inside a tell, a variable
	-- path in a POSIX file specifier fails to resolve).
	set folderFile to POSIX file folderPath
	
	tell application "Finder"
		activate
		open folderFile
	end tell
	delay 2
	
	tell application "Finder"
		set current view of front window to list view
	end tell
	delay 1
	
	-- Select the item by name in whichever window shows it. A repeat loop is
	-- used instead of a whose-clause (script variables in whose-clauses are
	-- unreliable inside tells).
	tell application "Finder"
		set matched to missing value
		repeat with w in (every window)
			try
				repeat with anItem in (every item of w)
					if (name of anItem as text) is itemName then
						set matched to anItem
						exit repeat
					end if
				end repeat
			end try
			if matched is not missing value then exit repeat
		end repeat
		if matched is not missing value then
			select matched
		end if
	end tell
	delay 1
	
	tell application "System Events"
		tell process "Finder"
			-- Find the first selected row anywhere; the AX hierarchy differs
			-- across macOS versions, so search instead of using a fixed path.
			set theRow to missing value
			repeat with w in (every window)
				try
					repeat with el in (entire contents of w)
						try
							if role of el is "AXRow" and selected of el is true then
								set theRow to el
								exit repeat
							end if
						end try
					end repeat
				end try
				if theRow is not missing value then exit repeat
			end repeat
			if theRow is missing value then
				return "NO SELECTED ROW FOUND (searched all windows)"
			end if
			perform action "AXShowMenu" of theRow
		end tell
	end tell
	delay 2
	
	tell application "System Events"
		tell process "Finder"
			set allUI to entire contents
			set menuItemNames to {}
			repeat with el in allUI
				try
					if role of el is "AXMenuItem" then
						set end of menuItemNames to (name of el as text)
					end if
				end try
			end repeat
			set diag to "menuItemCount=" & (count of menuItemNames)
			if pressName is not "" then
				repeat with el in allUI
					try
						if role of el is "AXMenuItem" and (name of el as text) contains pressName then
							perform action "AXPress" of el
							return "PRESSED: " & (name of el as text) & " | " & diag & " | ALL: " & (menuItemNames as text)
						end if
					end try
				end repeat
				return "NOT FOUND: " & pressName & " | " & diag & " | ALL: " & (menuItemNames as text)
			end if
			return diag & " | ALL: " & (menuItemNames as text)
		end tell
	end tell
end run
