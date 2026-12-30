-- Usage: osascript invoke_service.applescript <folderPath> <itemName> [serviceName]
-- Selects itemName in Finder, then opens Finder menu > Services, lists the
-- available services, and presses the one matching serviceName (default
-- "Clean Compress").
on run argv
	set folderPath to item 1 of argv
	set itemName to item 2 of argv
	set serviceName to "Clean Compress"
	if (count of argv) ≥ 3 then set serviceName to item 3 of argv
	
	set folderFile to POSIX file folderPath
	
	tell application "Finder"
		activate
		open folderFile
	end tell
	delay 2
	
	-- Find the window showing itemName, switch it to list view, select the item.
	tell application "Finder"
		set matched to missing value
		set matchedWindow to missing value
		repeat with w in (every window)
			try
				repeat with anItem in (every item of w)
					if (name of anItem as text) is itemName then
						set matched to anItem
						set matchedWindow to w
						exit repeat
					end if
				end repeat
			end try
			if matched is not missing value then exit repeat
		end repeat
		if matched is not missing value then
			set current view of matchedWindow to list view
		end if
	end tell
	delay 2
	
	tell application "Finder"
		if matched is not missing value then
			select matched
		else
			return "ITEM NOT FOUND: " & itemName
		end if
	end tell
	delay 1
	
	-- Open the Finder app menu, then its Services submenu.
	tell application "System Events"
		tell process "Finder"
			perform action "AXPress" of menu bar item "Finder" of menu bar 1
		end tell
	end tell
	delay 1
	
	tell application "System Events"
		tell process "Finder"
			set appMenu to menu 1 of menu bar item "Finder" of menu bar 1
			perform action "AXPress" of menu item "Services" of appMenu
		end tell
	end tell
	delay 1
	
	tell application "System Events"
		tell process "Finder"
			set appMenu to menu 1 of menu bar item "Finder" of menu bar 1
			set servicesMenu to menu 1 of menu item "Services" of appMenu
			set svcNames to {}
			repeat with mi in (every menu item of servicesMenu)
				try
					set end of svcNames to (name of mi as text)
				end try
			end repeat
			set diag to "services=[" & (svcNames as text) & "]"
			repeat with mi in (every menu item of servicesMenu)
				try
					if (name of mi as text) contains serviceName then
						perform action "AXPress" of mi
						return "PRESSED: " & (name of mi as text) & " | " & diag
					end if
				end try
			end repeat
			return "NOT FOUND: " & serviceName & " | " & diag
		end tell
	end tell
end run
