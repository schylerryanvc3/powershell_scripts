$ScriptVersion = "9.1"
# Change Log
# Added Browser Cache Function Clean
$LogDirectory = "C:\CleanupLogs"
$LargeFileThresholdGB = 1
$LargeDirThresholdGB = 5

$ExcludePathsForDirSearch = @(
    'C:\Windows',
    'C:\Program Files',
    'C:\Program Files (x86)',
    'C:\ProgramData'
)

if (-not (Test-Path -Path $LogDirectory)) {
    New-Item -ItemType Directory -Path $LogDirectory -Force | Out-Null
}

$logFileName = "SpaceAnalysis_{0}.log" -f (Get-Date -Format 'yyyyMMdd_HHmmss')
$logPath = Join-Path -Path $LogDirectory -ChildPath $logFileName

New-Item -ItemType File -Path $logPath -Force | Out-Null

function Log {
    param ([string]$message)
    $timestamp = Get-Date -Format "yyyy-MM-dd HH:mm:ss"
    $formattedMessage = "$timestamp - $message"
    $formattedMessage | Out-File -FilePath $logPath -Append
    Write-Host $message
}

function Get-FreeDiskSpace {
    param ([string]$DriveLetter = 'C')
    return (Get-PSDrive $DriveLetter).Free
}

# Cleanup & Reporting Functions

function FreeUp-OneDriveSpace {
    Log "--- Starting OneDrive 'Free up space' operation ---"
    
    # Find all directories in the user's profile that start with "OneDrive"
    $oneDrivePaths = Get-ChildItem -Path $env:USERPROFILE -Directory -Filter "OneDrive*" -ErrorAction SilentlyContinue
    
    if (-not $oneDrivePaths) {
        Log "No OneDrive folders found. Skipping."
        return
    }
    
    foreach ($path in $oneDrivePaths) {
        Log "Processing OneDrive folder: $($path.FullName)"
        Log "Setting all items to 'online-only'. This may take some time..."
        try {
            # Modify if needed
            # The +U attribute marks a file as unpinned (online-only).
            # The -P attribute removes the 'Always keep on this device' setting.
            # /s applies to all files, /d applies to directories.
            attrib +U -P "$($path.FullName)\*" /s /d
            Log "Successfully processed $($path.FullName)"
        } catch {
            Log "An error occurred while processing $($path.FullName): $_"
        }
    }
    
    Log "--- OneDrive 'Free up space' operation complete ---"
}

function Clean-TemporaryFiles {
    Log "--- Starting Temporary File Cleanup ---"
    
    Log "Clearing user and system temporary folders..."
    $tempPaths = @("$env:TEMP", "C:\Windows\Temp")
    foreach ($path in $tempPaths) {
        if (Test-Path $path) {
            Remove-Item -Path "$path\*" -Recurse -Force -ErrorAction SilentlyContinue
        }
    }
    
    Log "Cleaning Windows Update cache..."
    Stop-Service -Name wuauserv -Force -ErrorAction SilentlyContinue
    Remove-Item -Path "C:\Windows\SoftwareDistribution\Download\*" -Recurse -Force -ErrorAction SilentlyContinue
    Start-Service -Name wuauserv -ErrorAction SilentlyContinue
    
    Log "Cleaning Delivery Optimization files..."
    Remove-Item -Path "C:\Windows\SoftwareDistribution\DeliveryOptimization\*" -Recurse -Force -ErrorAction SilentlyContinue
    
    Log "Emptying Recycle Bin..."
    Clear-RecycleBin -Force -ErrorAction SilentlyContinue

    Log "--- Temporary File Cleanup Complete ---"
}

function Clean-BrowserCaches {
    Log "Starting Browser Cache Cleanup"

    # Chrome

    $chromeCachePath = Join-Path -Path $env:LOCALAPPDATA -ChildPath "Google\Chrome\User Data\Default\Cache"
    if (Test-Path $chromeCachePath) {
        Log "  Found Google Chrome cache. Clearing..."
        Remove-Item -Path "$chromeCachePath\*" -Recurse -Force -ErrorAction SilentlyContinue
    }

    # Edge
    $edgeCachePath = Join-Path -Path $env:LOCALAPPDATA -ChildPath "Microsoft\Edge\User Data\Default\Cache"
    if (Test-Path $edgeCachePath) {
        Log "  Found Microsoft Edge cache. Clearing..."
        Remove-Item -Path "$edgeCachePath\*" -Recurse -Force -ErrorAction SilentlyContinue
    }

    # Mozilla
    $firefoxProfilesPath = Join-Path -Path $env:APPDATA -ChildPath "Mozilla\Firefox\Profiles"
    if (Test-Path $firefoxProfilesPath) {
        Log "  Found Firefox profiles directory. Searching for caches..."
        Get-ChildItem -Path $firefoxProfilesPath -Directory | ForEach-Object {
            $profilePath = $_.FullName
            Log "    Processing Firefox profile: $($_.Name)"
            
            # Common cache folder names
            @("cache2", "Cache", "startupCache") | ForEach-Object {
                $cacheLocation = Join-Path -Path $profilePath -ChildPath $_
                if (Test-Path $cacheLocation) {
                    Log "      Clearing '$_' folder..."
                    Remove-Item -Path "$cacheLocation\*" -Recurse -Force -ErrorAction SilentlyContinue
                }
            }
        }
    }
    Log "Completed Browser Cache Cleanup"
}

function Report-LargeItems {
    Log "Large Item Analysis"

    # Find and REPORT large files
    Log "Searching for files larger than $LargeFileThresholdGB GB..."
    $largeFiles = Get-ChildItem -Path C:\ -Recurse -File -ErrorAction SilentlyContinue | Where-Object { !$_.PSIsContainer -and $_.Length -gt ($LargeFileThresholdGB * 1GB) }
    
    if ($largeFiles) {
        Log "Found Large File"
        foreach ($file in $largeFiles) {
            $fileSizeGB = [math]::Round($file.Length / 1GB, 2)
            Log "Found File: $($file.FullName) --- Size: $($fileSizeGB) GB"
        }
    } else {
        Log "No files larger than $LargeFileThresholdGB GB found."
    }

    # Report Large Directories
    Log "Searching for directories larger than $LargeDirThresholdGB GB. This may take a while..."
    $topLevelDirs = Get-ChildItem -Path C:\ -Directory -ErrorAction SilentlyContinue | Where-Object { $_.FullName -notin $ExcludePathsForDirSearch }
    
    Log "Found Large Directory"
    $largeDirsReport = @()
    foreach ($dir in $topLevelDirs) {
        try {
            $dirSize = (Get-ChildItem $dir.FullName -Recurse -File -ErrorAction SilentlyContinue | Measure-Object -Property Length -Sum).Sum
            if ($dirSize -gt ($LargeDirThresholdGB * 1GB)) {
                $dirSizeGB = [math]::Round($dirSize / 1GB, 2)
                Log "Found Directory: $($dir.FullName) --- Size: $($dirSizeGB) GB"
                $largeDirsReport += [PSCustomObject]@{
                    Path = $dir.FullName
                    SizeGB = $dirSizeGB
                }
            }
        } catch {
            Log "Could not process directory $($dir.FullName). Error: $_"
        }
    }
    Log "--- Large Item Analysis Complete ---"
    
    # Return the discovered items for the final report
    return @{LargeFiles = $largeFiles; LargeDirs = $largeDirsReport }
}


Log "====== Starting Disk Space Analysis (Version: $ScriptVersion) ======"
$spaceBeforeBytes = Get-FreeDiskSpace
Log "Initial free space: $([math]::Round($spaceBeforeBytes / 1GB, 2)) GB"

# Function Execution
FreeUp-OneDriveSpace
Clean-TemporaryFiles
Clean-BrowserCaches
$analysisResult = Report-LargeItems

# Report
Log "====== Analysis Complete (Version: $ScriptVersion) ======"
$spaceAfterBytes = Get-FreeDiskSpace
$spaceFreedGB = [math]::Round(($spaceAfterBytes - $spaceBeforeBytes) / 1GB, 2)
$currentFreeSpaceGB = [math]::Round($spaceAfterBytes / 1GB, 2)

$totalPotentialSavings = 0
$report = @"

--------------------------------------------------
          DISK SPACE REPORT
--------------------------------------------------
Space freed from OneDrive & temp files: $spaceFreedGB GB
Current free space:                     $currentFreeSpaceGB GB
--------------------------------------------------

The following large items were found. Review them and manually
delete any that are safe to remove to free up additional space.

--- Top 20 Largest Files Found (> $LargeFileThresholdGB GB) ---
"@

if ($analysisResult.LargeFiles) {
    $analysisResult.LargeFiles | Sort-Object -Property Length -Descending | Select-Object -First 20 | ForEach-Object {
        $fileSizeGB = [math]::Round($_.Length / 1GB, 2)
        $totalPotentialSavings += $_.Length
        $report += "`n  - $($_.FullName) ($($fileSizeGB) GB)"
    }
} else {
    $report += "`n  No large files found."
}

$report += "`n`n--- Large Directories Found (> $LargeDirThresholdGB GB) ---"

if ($analysisResult.LargeDirs) {
    $analysisResult.LargeDirs | Sort-Object -Property SizeGB -Descending | ForEach-Object {
        $report += "`n  - $($_.Path) ($($_.SizeGB) GB)"
    }
} else {
    $report += "`n  No large directories found."
}

$totalPotentialSavingsGB = [math]::Round($totalPotentialSavings / 1GB, 2)
$finalPotentialFreeSpace = $currentFreeSpaceGB + $totalPotentialSavingsGB
$spaceNeeded = 30 - $currentFreeSpaceGB

$report += @"

--------------------------------------------------
              ACTION SUMMARY
--------------------------------------------------
Potential space from deleting reported files: $totalPotentialSavingsGB GB
Estimated free space after deleting files:    $finalPotentialFreeSpace GB

"@

if ($currentFreeSpaceGB -ge 30) {
    $report += "SUCCESS: You already have more than 30 GB of free space."
} elseif ($finalPotentialFreeSpace -ge 30) {
    $report += "ACTION: You need to free at least $($spaceNeeded) GB. Deleting the large files listed above should be enough."
} else {
    $report += "WARNING: You need to free at least $($spaceNeeded) GB. Deleting the files above may NOT be enough. Further manual cleanup is required."
}

$report += "`n`nLog file saved to: $logPath"

Log $report
Write-Host $report -ForegroundColor Green