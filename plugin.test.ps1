# Checks plugin.ps1 with logs in the shape of agy 1.5.17's own (shortened real lines) and a stand-in for the agy
# command: no Antigravity, no network.
#   powershell -NoProfile -ExecutionPolicy Bypass -File plugin.test.ps1 (prints ok or throws).
$ErrorActionPreference = 'Stop'

function Assert-Equal($actual, $expected, [string] $what) {
    if ("$actual" -ne "$expected") {
        throw "${what}: expected '$expected', got '$actual'"
    }
}

# Loaded as the base loads a plugin (Scriptorium's docs/PLUGINS.md): in a module of its own.
$module = New-Module -ArgumentList (Join-Path $PSScriptRoot 'plugin.ps1') -ScriptBlock {
    param($file)
    $Hooks = . $file
    Export-ModuleMember -Variable Hooks
}
$hooks = & $module { $Hooks }

$said = New-Object System.Collections.ArrayList
$root = Join-Path ([IO.Path]::GetTempPath()) "scriptorium-antigravity-test-$PID"
$queue = Join-Path $root 'queue'
New-Item -ItemType Directory -Force $queue | Out-Null
function New-Context($fields = @{}) {
    $ctx = @{ Api = 1; Project = $root; Copy = $root; Worker = 1; QueueDir = $queue; Settings = @{}
        Report = { param($text) [void]$said.Add($text) }; Log = { param($text) [void]$said.Add($text) } }
    foreach ($key in $fields.Keys) {
        $ctx[$key] = $fields[$key]
    }
    return $ctx
}

try {
    # The manifest and the model list: a provider with the window that `/usage` names, and every model that a
    # complexity names.
    $manifest = Get-Content (Join-Path $PSScriptRoot 'plugin.json') -Raw | ConvertFrom-Json
    Assert-Equal "$($manifest.name) $($manifest.api) $($manifest.provider) $($manifest.skills) $($manifest.requires)" 'antigravity 1 True .agents/skills agy' 'the manifest'
    Assert-Equal (Test-Path (Join-Path $PSScriptRoot $manifest.card) -PathType Leaf) $true 'the picture behind the account cards'
    $models = Get-Content (Join-Path $PSScriptRoot 'models.json') -Raw | ConvertFrom-Json
    $named = @($models.complexities.PSObject.Properties | ForEach-Object { $_.Value.models }) | ForEach-Object { ($_ -split '@')[0] }
    Assert-Equal @($named | Where-Object { -not $models.models.$_ }).Count 0 'every model that the list names is in it'
    Assert-Equal (@('low', 'medium', 'high', 'design') | Where-Object { -not $models.complexities.$_ }).Count 0 'the base''s four complexities'
    # The two windows of each usage group, by the ids of `/usage`: the Gemini group's are the account's; the Claude
    # group's are windows of the Claude models alone, apart from the account's.
    Assert-Equal "$(@($models.windows.PSObject.Properties | ForEach-Object { "$($_.Name)=$($_.Value.seconds)/$([bool]$_.Value.keep)/$([bool]$_.Value.models)" }) -join ' ')" 'gemini-5h=18000/False/False gemini-weekly=604800/True/False 3p-5h=18000/False/True 3p-weekly=604800/False/True' 'the 5 hours and the week of each group'
    # Each model with the efforts agy has for it (`agy models`, agy 1.5.25, 2026-12-07, a paid plan): joined, the names
    # agy takes, and no other. A model with no efforts goes by its own name.
    $bare = @($models.models.PSObject.Properties | Where-Object { -not @($_.Value.efforts).Count } | ForEach-Object { $_.Name })
    $joined = @($models.models.PSObject.Properties | ForEach-Object { $name = $_.Name; if ($bare -contains $name) { $name } else { $_.Value.efforts | ForEach-Object { "$name-$_" } } })
    Assert-Equal ($joined -join ',') 'gemini-4-neon-low,gemini-4-neon-medium,gemini-4-neon-high,gemini-4-neon-xhigh,gemini-4-carbon-low,gemini-4-carbon-medium,gemini-4-carbon-high,gemini-4-hydrogen-low,gemini-4-hydrogen-medium,gemini-4-hydrogen-high,gemini-4-hydrogen-xhigh,gemini-pro-orchestrator-neon,gemini-pro-orchestrator,gemini-pro-orchestrator-argon,claude-opus-5-5-low,claude-opus-5-5-medium,claude-opus-5-5-high,claude-sonnet-5-5-low,claude-sonnet-5-5-medium,claude-sonnet-5-5-high' 'each model and effort as agy names it'
    # A model with no efforts says so itself (`[]`: left out, it would get the list's) and has no effort to join.
    Assert-Equal @($bare | Where-Object { -not $models.models.$_.PSObject.Properties['efforts'] -or $models.models.$_.effort }).Count 0 'a model with no efforts has an empty list and no effort'
    $picks = @($models.complexities.PSObject.Properties | ForEach-Object { $_.Value.models }) + @($models.models.PSObject.Properties | Where-Object { $bare -notcontains $_.Name } | ForEach-Object { "$($_.Name)@$($_.Value.effort)" })
    Assert-Equal @($picks | Where-Object { $model, $effort = $_ -split '@'; @($models.models.$model.efforts) -cnotcontains $effort -or @($models.efforts) -cnotcontains $effort }).Count 0 'every effort a pick names is the model''s own and in the list'

    # A run that did its job: a file written, a command that fails in the sandbox and passes outside it, the run's
    # words in pieces, a compaction, the result.
    $log = @(
        '{"event":"init","conversation_id":"c-7","init":{"model":"gemini-3.8-flash-low","cwd":"D:\\Work\\App-w1","tools":["run_command","write_file"],"permission_mode":"request-review"}}'
        '{"event":"step_update","step_update":{"conversation_id":"c-7","step_index":0,"state":"DONE","step_type":"user_input"}}'
        '{"event":"step_update","step_update":{"conversation_id":"c-7","step_index":1,"state":"DONE","step_type":"agent_response","duration_seconds":2.5,"usage":{"input_tokens":10550,"output_tokens":64,"thinking_tokens":0,"cache_read_tokens":0,"total_tokens":10614}}}'
        '{"event":"step_update","step_update":{"conversation_id":"c-7","step_index":2,"state":"ACTIVE","step_type":"tool","tool_name":"write_file","tool_info":{"name":"write_file","parameters":{"Overwrite":true,"Path":"D:\\Work\\App-w1\\e.txt"}}}}'
        '{"event":"step_update","step_update":{"conversation_id":"c-7","step_index":2,"state":"DONE","step_type":"tool","tool_name":"write_file","duration_seconds":0.1,"tool_info":{"name":"write_file","parameters":{"Overwrite":true,"Path":"D:\\Work\\App-w1\\e.txt"}}}}'
        '{"event":"step_update","step_update":{"conversation_id":"c-7","step_index":3,"state":"DONE","step_type":"agent_response","duration_seconds":2.6,"usage":{"input_tokens":2159,"output_tokens":93,"thinking_tokens":0,"cache_read_tokens":8506,"total_tokens":2252}}}'
        '{"event":"step_update","step_update":{"conversation_id":"c-7","step_index":4,"state":"ACTIVE","step_type":"tool","tool_name":"run_command","tool_info":{"name":"run_command","parameters":{"CommandLine":"git add -A"}}}}'
        '{"event":"step_update","step_update":{"conversation_id":"c-7","step_index":4,"state":"DONE","step_type":"tool","tool_name":"run_command","duration_seconds":2.0,"tool_info":{"name":"run_command","parameters":{"CommandLine":"git add -A"},"output":"Command exited with code 1.\n\nCommand output:\nfatal: Unable to create ''D:/Work/App-w1/.git/index.lock'': Permission denied\n{\"event\":\"result\",\"state\":\"DONE\",\"usage\":{}}"}}}'
        '{"event":"step_update","step_update":{"conversation_id":"c-7","step_index":5,"state":"DONE","step_type":"system_message","duration_seconds":0}}'
        '{"event":"step_update","step_update":{"conversation_id":"c-7","step_index":6,"state":"DONE","step_type":"error_message","duration_seconds":0}}'
        '{"event":"step_update","step_update":{"conversation_id":"c-7","step_index":7,"state":"ACTIVE","step_type":"agent_response","text_delta":"The ticket "}}'
        '{"event":"step_update","step_update":{"conversation_id":"c-7","step_index":7,"state":"DONE","step_type":"agent_response","text_delta":"is done.\n","duration_seconds":8.6,"usage":{"input_tokens":2316,"output_tokens":51,"thinking_tokens":0,"cache_read_tokens":8629,"total_tokens":2367}}}'
        '{"event":"step_update","step_update":{"conversation_id":"c-7","step_index":8,"state":"DONE","step_type":"checkpoint","duration_seconds":6.5,"usage":{"input_tokens":3120,"output_tokens":536,"thinking_tokens":0,"cache_read_tokens":9146,"total_tokens":3656}}}'
        '{"event":"result","result":{"conversation_id":"c-7","status":"SUCCESS","response":"The ticket is done.\n","duration_seconds":30.1,"num_turns":1,"usage":{"input_tokens":18145,"output_tokens":744,"thinking_tokens":0,"cache_read_tokens":26281,"total_tokens":18889}}}'
    )
    $read = & $hooks.ReadRun (New-Context @{ Text = ($log -join "`n") })
    Assert-Equal "$($read.Session) $($read.Ended) $($read.Error) '$($read.Kind)' $($read.Worked) $($read.Capped) $($read.ContainsKey('Cost')) $($read.Text.Trim())" "c-7 True False '' True False False The ticket is done." 'a run that did its job'
    $n = $read.Numbers
    Assert-Equal "$($n.requests) $($n.toolCalls) $($n.first) $($n.ctxMean) $($n.ctxMax) $($n.read) $($n.compactions)" '4 2 10550 11106 12266 26281 1' 'its numbers: a request is a step with a usage, its context the input and the cache'
    # The same log with Windows line ends and a line that is no JSON.
    $read = & $hooks.ReadRun (New-Context @{ Text = (@('agy 1.5.17') + $log) -join "`r`n" })
    Assert-Equal "$($read.Session) $($read.Ended) $($read.Numbers.toolCalls)" 'c-7 True 2' 'Windows line ends and a line that is no event'

    # The steps: a tool when it starts, with its command or its first text parameter. The run's words are no step.
    $steps = @($log | ForEach-Object { & $hooks.ReadStep (New-Context @{ Line = $_ }) } | Where-Object { $null -ne $_ })
    Assert-Equal ($steps -join ' | ') 'write_file: D:\Work\App-w1\e.txt | run_command: git add -A' 'the steps'
    Assert-Equal ($null -eq (& $hooks.ReadStep (New-Context @{ Line = 'not json {"event"' }))) $true 'a line that is no event is no step'

    # The end of a log.
    $end = & $hooks.ReadEnd (New-Context @{ Text = ($log -join "`n") })
    Assert-Equal "$($end.Error) '$($end.Detail)' $($end.Text.Trim())" "False '' The ticket is done." 'the end of a run that did its job'
    Assert-Equal ($null -eq (& $hooks.ReadEnd (New-Context @{ Text = ($log[0..7] -join "`n") }))) $true 'a log with no result has no end'
    $cut = & $hooks.ReadRun (New-Context @{ Text = ($log[0..7] -join "`n") })
    Assert-Equal "$($cut.Session) $($cut.Ended) $($cut.Numbers.requests) $($cut.Numbers.toolCalls)" 'c-7 False 2 2' 'a run whose process died: the session, no end'

    # Ends that are no success. A model the account cannot use and a missing sign-in: the account's, not the
    # ticket's. An error before any request with no known wording: 'start'. An error after work: the run's own. An
    # action nobody could approve: a success with no words, which names the action. A canceled run has a detail.
    function Read-End([string] $result) {
        $text = '{"event":"result","result":' + $result + '}'
        $run = & $hooks.ReadRun (New-Context @{ Text = $text })
        $end = & $hooks.ReadEnd (New-Context @{ Text = $text })
        return "$($run.Ended) $($run.Error) '$($run.Kind)' $($run.Worked) '$($run.Session)' $($run.Text) | $($end.Error) '$($end.Detail)'"
    }
    $none = '"usage":{"input_tokens":0,"output_tokens":0,"thinking_tokens":0,"cache_read_tokens":0,"total_tokens":0}'
    Assert-Equal (Read-End "{`"conversation_id`":`"`",`"status`":`"ERROR`",`"response`":`"`",`"error`":`"invalid model selection (--model \`"x\`" --effort \`"\`"): model x is not recognized`",`"num_turns`":0,$none,`"finished_reason`":`"error`"}") "True True 'model' False '' invalid model selection (--model `"x`" --effort `"`"): model x is not recognized | True ''" 'a model the account cannot use'
    Assert-Equal (Read-End "{`"conversation_id`":`"`",`"status`":`"ERROR`",`"response`":`"`",`"error`":`"authentication required`",`"num_turns`":0,$none}") "True True 'login' False '' authentication required | True ''" 'not signed in'
    Assert-Equal (Read-End "{`"conversation_id`":`"c-2`",`"status`":`"ERROR`",`"response`":`"`",`"error`":`"something else`",`"num_turns`":1,$none}") "True True 'start' False 'c-2' something else | True ''" 'an error before any request'
    Assert-Equal (Read-End '{"conversation_id":"c-2","status":"ERROR","response":"half","error":"tool failed","num_turns":1,"usage":{"total_tokens":500}}') "True True '' True 'c-2' tool failed | True ''" 'an error after work is the run''s own'
    # The service's own shortage, as agy 1.5.17 words it, in the middle of a session: held, not the ticket's failure.
    Assert-Equal (Read-End '{"conversation_id":"c-2","status":"ERROR","response":"","error":"Our servers are experiencing high traffic right now, please try again in a minute. (UNAVAILABLE (code 503): No capacity available for model gemini-3.8-flash-low on the server)","num_turns":2,"usage":{"total_tokens":20034},"finished_reason":"error"}') "True True 'limit' True 'c-2' Our servers are experiencing high traffic right now, please try again in a minute. (UNAVAILABLE (code 503): No capacity available for model gemini-3.8-flash-low on the server) | True ''" 'the service takes no request now'
    # The plan's 5-hour limit, as agy 1.5.18 words it after two hours of work: held with its session, not a failure.
    Assert-Equal (Read-End '{"conversation_id":"c-2","status":"ERROR","response":"\n\nWaiting for the test run to finish.\n","error":"Individual quota reached. Please upgrade your subscription to increase your limits. Resets in 2h28m33s.","duration_seconds":7264.5523725,"num_turns":1,"usage":{"input_tokens":2355777,"output_tokens":411400,"thinking_tokens":219862,"cache_read_tokens":65607221,"total_tokens":2767177},"finished_reason":"error"}') "True True 'limit' True 'c-2' Individual quota reached. Please upgrade your subscription to increase your limits. Resets in 2h28m33s. | True ''" 'the plan''s limit in the middle of a run'
    # The refusal names its reset, each part optional: the base holds the run until then with no probe. A shortage
    # names none.
    Assert-Equal ((@('Resets in 142h45m7s.', 'Resets in 2h28m33s.', 'Resets in 45m7s.', 'Resets in 7s.', 'Resets in 3h.', 'Resets in 500ms.', 'please try again in a minute') | ForEach-Object { & $module { param($text) Get-ResetSeconds $text } $_ }) -join ' ') '513907 8913 2707 7 10800 0 0' 'the seconds until the reset that a refusal names'
    $limited = & $hooks.ReadRun (New-Context @{ Text = '{"event":"result","result":{"conversation_id":"c-2","status":"ERROR","response":"","error":"Individual quota reached. Please upgrade your subscription to increase your limits. Resets in 2h28m33s.","num_turns":1,"usage":{"total_tokens":500}}}' })
    Assert-Equal ([math]::Abs([long]$limited.ResetsAt - [DateTimeOffset]::UtcNow.ToUnixTimeSeconds() - 8913) -le 5) $true 'a run at the plan''s limit names its reset'
    # The third-party group ran out after a tool call. Keep the conversation even with a partial response.
    $thirdParty = & $hooks.ReadRun (New-Context @{ Text = '{"event":"result","result":{"conversation_id":"c-3","status":"ERROR","response":"Now the view code.\n","error":"5-hour third-party usage limit reached. Switch to Gemini models or wait for your limit to reset. Resets in 4h46m54s. (response may be truncated)","usage":{"total_tokens":244634}}}' })
    Assert-Equal "$($thirdParty.Kind) $($thirdParty.Worked) $($thirdParty.Session)" 'limit True c-3' 'a third-party usage limit during a run'
    Assert-Equal ([math]::Abs([long]$thirdParty.ResetsAt - [DateTimeOffset]::UtcNow.ToUnixTimeSeconds() - 17214) -le 5) $true 'the third-party limit names its reset'
    $short = & $hooks.ReadRun (New-Context @{ Text = '{"event":"result","result":{"conversation_id":"c-2","status":"ERROR","response":"","error":"(UNAVAILABLE (code 503): No capacity available)","num_turns":2,"usage":{"total_tokens":20034}}}' })
    Assert-Equal "$($short.Kind) $([long]$short.ResetsAt)" 'limit 0' 'a shortage names no reset'
    Assert-Equal (Read-End '{"conversation_id":"c-2","status":"SUCCESS","response":"","num_turns":1,"usage":{"total_tokens":11737},"denied_actions":[{"action":"command","display_name":"Bash"}]}') "True True '' True 'c-2' Antigravity refused an action that needs approval: command | True 'refused: command'" 'an action nobody could approve ends the run: a failure'
    Assert-Equal (Read-End '{"conversation_id":"c-2","status":"SUCCESS","response":"Done without the web.","num_turns":1,"usage":{"total_tokens":11737},"denied_actions":[{"action":"read_url","display_name":"Web"}]}') "True False '' True 'c-2' Done without the web. | False 'refused: read_url'" 'a run that was refused an action and still finished'
    Assert-Equal (Read-End '{"conversation_id":"c-2","status":"CANCELED","response":"stopped","num_turns":1,"usage":{"total_tokens":9}}') "True True '' True 'c-2' stopped | True 'canceled'" 'a canceled run'

    # The usage that `/usage` prints: every window by its bucket's id, the share used from the share left. A window
    # that models.json does not name is in the answer too: the base leaves it out.
    $usageLine = '{"event":"command_result","command":{"name":"usage","data":{"description":"d","groups":[{"name":"Gemini Models","buckets":[{"id":"gemini-weekly","name":"Weekly Limit Remaining","window":"weekly","remaining_fraction":0.75,"reset_time":"2026-12-02T14:18:41Z"},{"id":"gemini-5h","window":"5h","remaining_fraction":1,"reset_time":"1970-01-01T00:00:00Z"}]},{"name":"Claude and GPT models","buckets":[{"id":"3p-weekly","window":"weekly","remaining_fraction":0.5,"reset_time":"1970-01-01T00:00:00Z"}]}]}}}'
    $usageResult = '{"event":"result","result":{"conversation_id":"","status":"SUCCESS","response":"Gemini Models Weekly Limit Remaining 75 percent","duration_seconds":0,"num_turns":0,"usage":{"input_tokens":0,"total_tokens":0}}}'
    $usage = & $module { param($text) Read-UsageText $text } "$usageLine`n$usageResult"
    Assert-Equal "$(@($usage.Windows.Keys | Sort-Object) -join ',') $($usage.Windows.'gemini-weekly'.Used) $($usage.Windows.'gemini-weekly'.ResetsAt) $($usage.Windows.'gemini-5h'.Used) $($usage.Windows.'gemini-5h'.ResetsAt) $($usage.Windows.'3p-weekly'.Used) '$($usage.Refused)'" "3p-weekly,gemini-5h,gemini-weekly 0.25 1796221121 0 0 0.5 ''" 'the usage reading'
    Assert-Equal ($null -eq (& $module { param($text) Read-UsageText $text } ($log -join "`n"))) $true 'a run''s log holds no usage'
    # A used-up week, as agy 1.5.18 prints it: the 5 hours are `disabled` and name no reset.
    $weekOut = '{"event":"command_result","command":{"name":"usage","data":{"groups":[{"name":"Gemini Models","buckets":[{"id":"gemini-weekly","window":"weekly","remaining_fraction":0,"reset_time":"2026-12-04T07:06:58Z"},{"id":"gemini-5h","window":"5h","disabled":true,"remaining_fraction":0.41720134019851685}]}]}}}'
    $usage = & $module { param($text) Read-UsageText $text } $weekOut
    Assert-Equal "$($usage.Windows.'gemini-weekly'.Used) $($usage.Windows.'gemini-weekly'.ResetsAt) $($usage.Windows.'gemini-5h'.ResetsAt)" '1 1796368018 0' 'a used-up week whose 5 hours name no reset'

    # A stand-in for the agy command, first on the PATH: the hooks name its path and never start it.
    $bin = Join-Path $root 'bin'
    New-Item -ItemType Directory -Force $bin | Out-Null
    if ($env:OS -eq 'Windows_NT') {
        Set-Content (Join-Path $bin 'agy.cmd') '@echo off' -Encoding ascii
        $env:PATH = "$bin;$env:PATH"
    } else {
        Set-Content (Join-Path $bin 'agy') '#!/bin/sh' -Encoding ascii
        & chmod +x (Join-Path $bin 'agy')
        $env:PATH = "${bin}:$env:PATH"
    }

    # The command of a run: the prompt, the log's form, the model, the run's settings, the other folder. The settings
    # hold the run's commands as rules (two each: by its start, and a pattern for the whole line, which a Windows
    # shell needs) and the project's rules in Antigravity's syntax, not another tool's. The effort
    # joined to the model, no variable, and a line in the worker's log for the MCP server it does not hand over.
    $run = @{
        Prompt = 'Do ticket #5.'; Session = ''; Model = 'gemini-4-hydrogen'; Effort = 'high'; Advisor = ''; CompactAt = 0; Cap = 0
        Login = 'C:/logins/a'; Commands = @('git', 'gh', 'unity command'); Tools = @('Bash(dotnet:*)', 'read_url(github.com)', 'mcp__Docs')
        Dir = $root; AddDirs = @('D:/Work/App-w1'); McpServers = [ordered]@{ Docs = @{ command = 'docs' } }
    }
    $command = & $hooks.GetCommand (New-Context @{ Run = $run })
    $settingsFile = Join-Path $queue 'run-settings.json'
    Assert-Equal ((Split-Path $command.FilePath -Leaf) -replace '\.cmd$', '') 'agy' 'the agy command on the PATH'
    Assert-Equal ($command.Arguments -join ' ') "-p `"Do ticket #5.`" --output-format stream-json --model gemini-4-hydrogen-high --settings `"$settingsFile`" --add-dir `"D:/Work/App-w1`"" 'the arguments of a run'
    $allowed = @((Get-Content $settingsFile -Raw | ConvertFrom-Json).permissions.allow)
    $words = '( +("[^"`$]*"|''[^'']*''|[^\s;|&<>`$()"'']+))*'
    Assert-Equal ($allowed -join ' ') "command(git) command(regex:git$words) command(gh) command(regex:gh$words) command(unity command) command(regex:unity command$words) read_url(github.com)" 'the run''s rules'
    # The pattern covers a whole line, as Antigravity reads it: the command with plain words and quoted text.
    $line = '^(?:' + $allowed[1].Substring('command(regex:'.Length).TrimEnd(')') + ')$'
    foreach ($passes in @('git', 'git add docs/PROVIDERS.md', 'git commit -m "probe (two); x"', "git commit -m 'it costs `$5'",
            "git stash drop 'stash@{0}'", 'git log HEAD@{1}', 'git push -u origin t11')) {
        Assert-Equal ($passes -match $line) $true "a line the rule covers: $passes"
    }
    # The base playbook's own lines with braces and a quoted filter, under the rule of `gh`.
    $ghLine = '^(?:' + $allowed[3].Substring('command(regex:'.Length).TrimEnd(')') + ')$'
    foreach ($passes in @('gh api --silent -X POST repos/{owner}/{repo}/issues/comments/7/reactions -f content=eyes',
            "gh api repos/{owner}/{repo}/issues/11/comments --jq '.[] | select(.author_association | IN(`"OWNER`")) | {id, body}'")) {
        Assert-Equal ($passes -match $ghLine) $true "a line the rule covers: $passes"
    }
    foreach ($refused in @('git status; hostname', 'git status && hostname', 'git log | more', 'git log > x.txt',
            'git commit -m "a $(hostname)"', 'git commit -m "a `b"', 'git add (hostname)', 'git add $env:X', 'gitk',
            "git status`nhostname")) {
        Assert-Equal ($refused -match $line) $false "a line the rule does not cover: $refused"
    }
    Assert-Equal "$($command.Env.Count) $($said[-1])" '0 Antigravity gets no MCP servers from the plugins yet: Docs' 'no variable, and the MCP server named in the log'
    # A resumed run with no MCP server and no rule.
    $said.Clear()
    $held = @{ Prompt = 'Go on.'; Session = 'c-7'; Model = 'gemini-3.8-flash'; Effort = 'medium'; Login = ''; Commands = @(); Tools = @(); Dir = $root; AddDirs = @(); McpServers = @{} }
    $command = & $hooks.GetCommand (New-Context @{ Run = $held })
    Assert-Equal ($command.Arguments -join ' ') "-p `"Go on.`" --output-format stream-json --model gemini-3.8-flash-medium --settings `"$settingsFile`" --conversation c-7" 'the arguments of a resumed run'
    Assert-Equal "$(Get-Content $settingsFile -Raw) $($said.Count)" '{"permissions":{"allow":[]}} 0' 'no rule, and nothing in the log'
    # The rules of this plugin's own setting go as they are, after the commands' and before the older form's.
    $said.Clear()
    $own = New-Context @{ Run = $run; Settings = @{ allowedTools = @('write_file(docs/)', '', 'command(dotnet)') } }
    [void](& $hooks.GetCommand $own)
    $allowed = @((Get-Content $settingsFile -Raw | ConvertFrom-Json).permissions.allow)
    Assert-Equal (@($allowed | Select-Object -Skip 6) -join ' ') 'write_file(docs/) command(dotnet) read_url(github.com)' 'the plugin''s own rules'
    # With no effort, the model's name goes as it is.
    $held.Model = 'gemini-3.8-flash-low'; $held.Effort = ''
    Assert-Equal (@((& $hooks.GetCommand (New-Context @{ Run = $held })).Arguments)[5]) 'gemini-3.8-flash-low' 'a run with no effort'

    # A probe: the base runs the command, and ReadProbe reads what it printed.
    $probe = & $hooks.GetProbe (New-Context @{ Login = ''; Dir = $root })
    Assert-Equal "$((Split-Path $probe.FilePath -Leaf) -replace '\.cmd$', '') $($probe.Arguments -join ' ') $($probe.Env.Count)" 'agy -p /usage --output-format stream-json 0' 'the probe command'
    $probe = & $hooks.ReadProbe (New-Context @{ Text = "$usageLine`n$usageResult" })
    Assert-Equal "$($probe.Answered) '$($probe.Kind)' $($probe.Usage.Windows.'gemini-weekly'.Used) $($probe.Text)" "True '' 0.25 Gemini Models Weekly Limit Remaining 75 percent" 'a probe that the login answered'
    $probe = & $hooks.ReadProbe (New-Context @{ Text = '{"event":"result","result":{"conversation_id":"","status":"ERROR","response":"","error":"authentication required","num_turns":0,"usage":{"total_tokens":0}}}' })
    Assert-Equal "$($probe.Answered) $($probe.Kind) $($null -eq $probe.Usage) $($probe.Text)" 'True login True authentication required' 'a probe of a login that is not signed in'
    $probe = & $hooks.ReadProbe (New-Context @{ Text = '' })
    Assert-Equal "$($probe.Answered) '$($probe.Kind)' $($null -eq $probe.Usage)" "False '' True" 'a probe that printed nothing'

    # A compaction: the run's own command with /compact on the held session, and the line from what it printed. The
    # log function is the context's own, so the line for an MCP server reaches it.
    $said.Clear()
    $held.McpServers = @{ Docs = @{ command = 'docs' } }
    $command = & $hooks.GetCompact (New-Context @{ Run = $held })
    Assert-Equal (($command.Arguments | Select-Object -First 2) -join ' ') '-p /compact' 'the compaction''s prompt'
    Assert-Equal "$(@($command.Arguments) -join ' ' -match '--conversation c-7$') $($said[-1])" 'True Antigravity gets no MCP servers from the plugins yet: Docs' 'the compaction of the held session, and the MCP server in the log'
    Assert-Equal (& $hooks.ReadCompact (New-Context @{ Text = ($log -join "`n") })) 'the session is compacted.' 'a compaction'
    Assert-Equal ($null -eq (& $hooks.ReadCompact (New-Context @{ Text = ($log[0..7] -join "`n") }))) $true 'a compaction that failed gives no line'
    Assert-Equal "$($hooks.ContainsKey('Probe')) $($hooks.ContainsKey('Compact'))" 'False False' 'the base starts the probe and the compaction'

    # The login's email, from agy's own logs: the newest log that has the sign-in line, a newer one without it passed
    # over; none with no log that names it, and with no folder.
    $logs = Join-Path $root 'log'
    New-Item -ItemType Directory -Force $logs | Out-Null
    Set-Content (Join-Path $logs 'cli-20260101_000000.log') 'I0101 00:00:00.1 1 server_oauth.go:226] OAuth: authenticated successfully as old@example.com'
    Set-Content (Join-Path $logs 'cli-20260102_000000.log') @('I0102 start', 'I0102 00:00:00.1 1 server_oauth.go:226] OAuth: authenticated successfully as new@example.com', 'I0102 more')
    Set-Content (Join-Path $logs 'cli-20260103_000000.log') 'I0103 a start that has not signed in yet'
    Set-Content (Join-Path $logs 'cli.log') 'cli-20260103_000000.log'
    $read = { param($dir) & $module { param($dir) Get-LogEmail $dir } $dir }
    Assert-Equal (& $read $logs) 'new@example.com' 'the email of the newest log that names it'
    Assert-Equal "'$(& $read $queue)' '$(& $read (Join-Path $root 'none'))'" "'' ''" 'no email with no log that names it, and with no folder'
    $login = & $hooks.GetLogin (New-Context @{ Login = '' })
    Assert-Equal "$($login.SignedIn) $($login.PlanSize) '$($login.Plan)' $($login.Email -eq $login.Stamp)" "True 1 '' True" 'a login counts as signed in, on a plan of size 1, with its email as its stamp'
} finally {
    Remove-Item $root -Recurse -Force -ErrorAction SilentlyContinue
}

Write-Output 'ok'
