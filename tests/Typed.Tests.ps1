# Typed table cells: how a cell is parsed (ConvertTo-KubectlValue), and what the typed objects do in the
# pipeline (sort, filter, measure) and on screen. Offline; see TestHelpers.ps1.

BeforeAll {
    . (Join-Path $PSScriptRoot 'TestHelpers.ps1')
    $script:module = Import-SpecialKSource

    function ConvertTo-Cell {
        param([string]$Text, [string]$Column)
        & $script:module { param($t, $c) ConvertTo-KubectlValue -Text $t -Column $c } $Text $Column
    }
}

AfterAll {
    Remove-SpecialKSource
}

Describe 'ConvertTo-KubectlValue' {
    It '<Column> "<Text>" has value <Expected> and still prints as "<Text>"' -ForEach @(
        @{ Column = 'RESTARTS'; Text = '0'; Expected = 0 }
        @{ Column = 'RESTARTS'; Text = '3'; Expected = 3 }
        @{ Column = 'RESTARTS'; Text = '2 (3h15m ago)'; Expected = 2 }
        @{ Column = 'RESTARTS'; Text = '13 (5m ago)'; Expected = 13 }
        @{ Column = 'UP-TO-DATE'; Text = '2'; Expected = 2 }
        @{ Column = 'AVAILABLE'; Text = '0'; Expected = 0 }
        @{ Column = 'DATA'; Text = '3'; Expected = 3 }
        @{ Column = 'CPU(cores)'; Text = '250m'; Expected = 250 }
        @{ Column = 'CPU(cores)'; Text = '1m'; Expected = 1 }
        @{ Column = 'CPU(cores)'; Text = '2'; Expected = 2000 }
        @{ Column = 'MEMORY(bytes)'; Text = '128Mi'; Expected = 134217728 }
        @{ Column = 'MEMORY(bytes)'; Text = '13Mi'; Expected = 13631488 }
        @{ Column = 'MEMORY(bytes)'; Text = '1024Mi'; Expected = 1073741824 }
        @{ Column = 'MEMORY(bytes)'; Text = '2Gi'; Expected = 2147483648 }
        @{ Column = 'MEMORY(bytes)'; Text = '512Ki'; Expected = 524288 }
        @{ Column = 'MEMORY(bytes)'; Text = '1000'; Expected = 1000 }
        @{ Column = 'MEMORY(bytes)'; Text = '5M'; Expected = 5000000 }
        @{ Column = 'CAPACITY'; Text = '1Gi'; Expected = 1073741824 }
        @{ Column = 'CPU(%)'; Text = '5%'; Expected = 5 }
        @{ Column = 'MEMORY(%)'; Text = '26%'; Expected = 26 }
    ) {
        $cell = ConvertTo-Cell $Text $Column
        $cell.GetType().Name | Should -Be 'KubectlValue'
        $cell.Value | Should -Be $Expected
        $cell.ToString() | Should -BeExactly $Text
        "$cell" | Should -BeExactly $Text
    }

    It 'READY "<Text>" is the ready fraction <Expected>' -ForEach @(
        @{ Text = '1/1'; Expected = 1.0 }
        @{ Text = '0/1'; Expected = 0.0 }
        @{ Text = '0/2'; Expected = 0.0 }
        @{ Text = '1/2'; Expected = 0.5 }
        @{ Text = '3/3'; Expected = 1.0 }
        @{ Text = '0/0'; Expected = 1.0 }
    ) {
        $cell = ConvertTo-Cell $Text 'READY'
        $cell.Value | Should -Be $Expected
        $cell.ToString() | Should -BeExactly $Text
    }

    It '<Column> "<Text>" is a duration of <Seconds> seconds' -ForEach @(
        @{ Column = 'AGE'; Text = '0s'; Seconds = 0 }
        @{ Column = 'AGE'; Text = '45s'; Seconds = 45 }
        @{ Column = 'AGE'; Text = '5m12s'; Seconds = 312 }
        @{ Column = 'AGE'; Text = '90m'; Seconds = 5400 }
        @{ Column = 'AGE'; Text = '3h15m'; Seconds = 11700 }
        @{ Column = 'AGE'; Text = '3d13h'; Seconds = 306000 }
        @{ Column = 'AGE'; Text = '120d'; Seconds = 10368000 }
        @{ Column = 'AGE'; Text = '2y45d'; Seconds = 66960000 }
        @{ Column = 'LAST SEEN'; Text = '112s'; Seconds = 112 }
        @{ Column = 'LAST SEEN'; Text = '6m52s'; Seconds = 412 }
        @{ Column = 'DURATION'; Text = '5s'; Seconds = 5 }
    ) {
        $cell = ConvertTo-Cell $Text $Column
        $cell.Value | Should -BeOfType [timespan]
        $cell.Value.TotalSeconds | Should -Be $Seconds
        $cell.ToString() | Should -BeExactly $Text
    }

    It '<Column> "<Text>" has no value but keeps its text' -ForEach @(
        @{ Column = 'AGE'; Text = '<unknown>' }
        @{ Column = 'AGE'; Text = '<invalid>' }
        @{ Column = 'LAST SEEN'; Text = '<unknown>' }
        @{ Column = 'CPU(%)'; Text = '<unknown>' }
        @{ Column = 'MEMORY(%)'; Text = '<unknown>' }
        @{ Column = 'DURATION'; Text = '<none>' }
    ) {
        $cell = ConvertTo-Cell $Text $Column
        $cell.GetType().Name | Should -Be 'KubectlValue'
        $cell.Value | Should -BeNullOrEmpty
        $cell.ToString() | Should -BeExactly $Text
    }

    It 'leaves <Column> "<Text>" a plain string' -ForEach @(
        @{ Column = 'RESTARTS'; Text = 'many' }
        @{ Column = 'RESTARTS'; Text = '3 restarts' }
        @{ Column = 'AGE'; Text = '5 weeks' }
        @{ Column = 'AGE'; Text = '12' }
        @{ Column = 'AGE'; Text = '5x' }
        @{ Column = 'READY'; Text = '1' }
        @{ Column = 'READY'; Text = '1/x' }
        @{ Column = 'CPU(cores)'; Text = '1.5.2' }
        @{ Column = 'MEMORY(bytes)'; Text = '12Zi' }
        @{ Column = 'CPU(%)'; Text = '5' }
        @{ Column = 'AGE'; Text = '' }
    ) {
        $cell = ConvertTo-Cell $Text $Column
        $cell | Should -BeOfType [string]
        $cell | Should -BeExactly $Text
    }

    It 'never types a column that is not in the map, however numeric it looks' -ForEach @(
        @{ Column = 'NAME'; Text = '12' }
        @{ Column = 'STATUS'; Text = '1/1' }
        @{ Column = 'PORT(S)'; Text = '80' }
        @{ Column = 'CLUSTER-IP'; Text = '10.43.0.1' }
    ) {
        $cell = ConvertTo-Cell $Text $Column
        $cell | Should -BeOfType [string]
    }
}

Describe 'KubectlValue in a pipeline' {
    BeforeAll {
        # rows built straight from text, so no fake kubectl is involved
        function New-Rows {
            param([string]$Column, [string[]]$Texts)
            $i = 0
            foreach ($text in $Texts) {
                $row = [ordered]@{ NAME = "r$i" }
                $row[$Column] = ConvertTo-Cell $text $Column
                $i++
                [pscustomobject]$row
            }
        }
    }

    It 'sorts restarts by number, 10 after 9' {
        $rows = New-Rows RESTARTS @('10 (5m ago)', '9', '100', '0', '2 (3h15m ago)')
        ($rows | Sort-Object RESTARTS | ForEach-Object { "$($_.RESTARTS)" }) | Should -Be @('0', '2 (3h15m ago)', '9', '10 (5m ago)', '100')
        ($rows | Sort-Object RESTARTS -Descending | Select-Object -First 1).RESTARTS.ToString() | Should -Be '100'
    }

    It 'keeps text equality working for cells that compare by value' {
        $rows = New-Rows READY @('1/1', '0/1', '2/2')
        @($rows | Where-Object READY -eq '1/1').Count | Should -Be 1
        @($rows | Where-Object READY -ne '1/1').Count | Should -Be 2
        @(New-Rows RESTARTS @('3 (5m ago)') | Where-Object RESTARTS -eq '3 (5m ago)').Count | Should -Be 1
    }

    It 'reads a kubectl-style duration on the right of a comparison' {
        $rows = New-Rows AGE @('45s', '59m', '2h', '3d13h')
        @($rows | Where-Object AGE -lt '1h').Count | Should -Be 2
        @($rows | Where-Object AGE -gt '1d').Count | Should -Be 1
    }

    It 'filters restarts with -gt, -ge, -lt, -eq against numbers' {
        $rows = New-Rows RESTARTS @('10 (5m ago)', '9', '100', '0', '3')
        @($rows | Where-Object RESTARTS -gt 3).Count | Should -Be 3
        @($rows | Where-Object RESTARTS -ge 3).Count | Should -Be 4
        @($rows | Where-Object RESTARTS -lt 3).Count | Should -Be 1
        @($rows | Where-Object RESTARTS -eq 3).Count | Should -Be 1
        @($rows | Where-Object RESTARTS -eq 10).Count | Should -Be 1
        @($rows | Where-Object { $_.RESTARTS -gt 3.5 }).Count | Should -Be 3
        @($rows | Where-Object { 9 -lt $_.RESTARTS }).Count | Should -Be 2
    }

    It 'sorts and filters ages as durations, not text' {
        $rows = New-Rows AGE @('3d13h', '45s', '5m12s', '120d', '3h15m', '2y45d')
        ($rows | Sort-Object AGE | ForEach-Object { "$($_.AGE)" }) | Should -Be @('45s', '5m12s', '3h15m', '3d13h', '120d', '2y45d')
        @($rows | Where-Object AGE -lt (New-TimeSpan -Hours 1)).Count | Should -Be 2
        @($rows | Where-Object AGE -gt (New-TimeSpan -Days 4)).Count | Should -Be 2
        @($rows | Where-Object { $_.AGE -ge [timespan]::FromDays(120) }).Count | Should -Be 2
    }

    It 'orders cells without a value after every real value, so -lt filters leave them out' {
        $rows = New-Rows AGE @('<unknown>', '5m', '1d')
        ($rows | Sort-Object AGE | ForEach-Object { "$($_.AGE)" }) | Should -Be @('5m', '1d', '<unknown>')
        @($rows | Where-Object AGE -lt (New-TimeSpan -Hours 1)).Count | Should -Be 1
    }

    It 'does not throw when a typed cell is mixed with a plain string' {
        $rows = @(New-Rows AGE @('5m', '1d')) + [pscustomobject]@{ NAME = 'odd'; AGE = '5 weeks' }
        { $rows | Sort-Object AGE } | Should -Not -Throw
        ($rows | Sort-Object AGE | Select-Object -First 1).NAME | Should -Be 'r0'
    }

    It 'sorts cpu and memory by quantity, not by text' {
        ((New-Rows 'CPU(cores)' @('250m', '1m', '1', '12m')) | Sort-Object 'CPU(cores)' | ForEach-Object { "$($_.'CPU(cores)')" }) |
            Should -Be @('1m', '12m', '250m', '1')
        ((New-Rows 'MEMORY(bytes)' @('1Gi', '128Mi', '900Ki', '1000')) | Sort-Object 'MEMORY(bytes)' | ForEach-Object { "$($_.'MEMORY(bytes)')" }) |
            Should -Be @('1000', '900Ki', '128Mi', '1Gi')
    }

    It 'sorts ready counts by fraction, so unready sorts first' {
        $rows = New-Rows READY @('1/1', '0/2', '1/2', '3/3')
        ($rows | Sort-Object READY | Select-Object -First 1).READY.ToString() | Should -Be '0/2'
        @($rows | Where-Object READY -lt 1).Count | Should -Be 2
    }

    It 'sums and averages numeric columns with Measure-Object' {
        $cpu = New-Rows 'CPU(cores)' @('250m', '1m', '12m')
        ($cpu | Measure-Object 'CPU(cores)' -Sum).Sum | Should -Be 263
        $memory = New-Rows 'MEMORY(bytes)' @('1Mi', '2Mi')
        ($memory | Measure-Object 'MEMORY(bytes)' -Sum -Average).Average | Should -Be 1572864
    }

    It 'keeps -eq against a typed value and groups equal values' {
        $rows = New-Rows RESTARTS @('3', '3', '4')
        @($rows | Group-Object RESTARTS).Count | Should -Be 2
        ($rows[0].RESTARTS -eq $rows[1].RESTARTS) | Should -BeTrue
    }

    It 'compares typed cells by value, not by the text they happen to share' {
        # a cpu cell printed 1 is 1000 millicores: it is not 1, and it is 1000
        $cpu = (New-Rows 'CPU(cores)' @('1'))[0].'CPU(cores)'
        ($cpu -eq 1) | Should -BeFalse
        ($cpu -eq 1000) | Should -BeTrue
        ($cpu -eq '1') | Should -BeFalse
        ($cpu -eq '1000m') | Should -BeFalse
        ($cpu -eq '1000') | Should -BeTrue
        $rows = New-Rows 'CPU(cores)' @('1', '1000m', '250m')
        @($rows | Where-Object 'CPU(cores)' -eq 1000).Count | Should -Be 2
        @($rows | Where-Object 'CPU(cores)' -eq 1).Count | Should -Be 0
        @($rows | Where-Object 'CPU(cores)' -eq '250m').Count | Should -Be 1
        # the same quantity written two ways is one group
        @($rows | Group-Object 'CPU(cores)').Count | Should -Be 2
        # equal values hash alike, whatever their numeric type
        $asDouble = & $script:module { [KubectlValue]::new([double]1000) }
        $cpu.Equals($asDouble) | Should -BeTrue
        $cpu.GetHashCode() | Should -Be $asDouble.GetHashCode()
    }

    It 'does not treat cells without a value as equal to everything' {
        $unknown = (New-Rows AGE @('<unknown>'))[0].AGE
        ($unknown -eq 'banana') | Should -BeFalse
        ($unknown -eq '<none>') | Should -BeFalse
        ($unknown -eq '<unknown>') | Should -BeTrue
        ($unknown -eq '<UNKNOWN>') | Should -BeTrue
        $none = (New-Rows AGE @('<none>'))[0].AGE
        ($unknown -eq $none) | Should -BeFalse
        ($none -eq $none) | Should -BeTrue
        @(New-Rows AGE @('<unknown>', '<none>', '<unknown>') | Group-Object AGE).Count | Should -Be 2
        (New-Rows AGE @('<unknown>', '5m') | Sort-Object AGE | Select-Object -First 1).AGE.ToString() | Should -Be '5m'
    }

    It 'exports and formats the original text' {
        $rows = New-Rows RESTARTS @('2 (3h15m ago)', '9')
        ($rows | ConvertTo-Csv -NoTypeInformation) | Should -Contain '"r0","2 (3h15m ago)"'
        ($rows | Format-List | Out-String) | Should -Match 'RESTARTS : 2 \(3h15m ago\)'
        "$($rows[0].RESTARTS)" | Should -BeExactly '2 (3h15m ago)'
        $rows[0].RESTARTS -match '3h15m' | Should -BeTrue
    }
}

Describe 'typed cells from k, on the fixtures' {
    BeforeDiscovery {
        . (Join-Path $PSScriptRoot 'TestHelpers.ps1')
        # every converted fixture except the one that only repeats get-deployment by another spelling
        $script:viewCases = Get-FixtureManifest | Where-Object { $_.typeName -and $_.name -notmatch 'slash|by-name' } |
            ForEach-Object { @{ Name = $_.name; Kargs = @($_.args); TypeName = $_.typeName } }
    }

    BeforeAll {
        Enable-RealKubectlTripwire
        Install-FakeKubectl -Module $script:module
        # the same format file the build ships, generated from the fixtures
        $script:formatFile = Join-Path ([System.IO.Path]::GetTempPath()) "specialK-typed-$([guid]::NewGuid().ToString('N')).format.ps1xml"
        & (Join-Path $script:RepoRoot 'repoScripts' 'New-FormatFile.ps1') -OutPath $script:formatFile 6>$null
        Update-FormatData -PrependPath $script:formatFile
    }

    AfterAll {
        Remove-FakeKubectl
        Disable-RealKubectlTripwire
        Remove-Item $script:formatFile -ErrorAction Ignore
    }

    BeforeEach {
        Reset-FakeKubectl
        Register-ManifestFixtures
    }

    It 'prints the same cell text as kubectl for <Name>' -ForEach $script:viewCases {
        $lines = Get-FixtureLines $Name
        $expected = Get-ExpectedTable $lines
        $objects = @(k @Kargs)
        $objects.Count | Should -Be $expected.Rows.Count

        # property text: ToString of every cell is the fixture cell, typed or not
        for ($i = 0; $i -lt $objects.Count; $i++) {
            foreach ($column in $expected.Columns) {
                "$($objects[$i].$column)" | Should -BeExactly $expected.Rows[$i].$column
            }
        }

        # on screen: with the generated view the cells show up in the same order, with the original text
        $rendered = @(($objects | Format-Table | Out-String -Width 3000) -split "`r?`n" | Where-Object { $_.Trim() })
        # two lines of header and rule, then one line per object
        $rendered.Count | Should -Be ($expected.Rows.Count + 2)
        for ($i = 0; $i -lt $expected.Rows.Count; $i++) {
            $cells = @($expected.Columns | ForEach-Object { $expected.Rows[$i].$_ } | Where-Object { $_ })
            $pattern = '^\s*' + (($cells | ForEach-Object { [regex]::Escape($_) }) -join '\s+') + '\s*$'
            $rendered[$i + 2] | Should -Match $pattern
        }
    }

    It 'types the typed columns of <Name> and leaves the others as strings' -ForEach $script:viewCases {
        $typedColumns = & $script:module { $script:KubectlColumnKinds.Keys }
        $objects = @(k @Kargs)
        foreach ($object in $objects) {
            foreach ($property in $object.PSObject.Properties) {
                if ($property.Name -notin $typedColumns) {
                    $property.Value | Should -BeOfType [string] -Because "$($property.Name) is not a typed column"
                }
            }
        }
    }

    It 'sorts k get pod by age as a duration and filters it with a TimeSpan' {
        Set-FakeKubectl -Arguments get, pod -Text @'
NAME   READY   STATUS    RESTARTS      AGE
a      1/1     Running   10 (5m ago)   3d13h
b      1/1     Running   9             45s
c      0/2     Running   100           5m12s
d      1/1     Running   0             120d
'@
        $pods = @(k get pod)
        ($pods | Sort-Object AGE).NAME | Should -Be @('b', 'c', 'a', 'd')
        ($pods | Sort-Object RESTARTS).NAME | Should -Be @('d', 'b', 'a', 'c')
        ($pods | Where-Object RESTARTS -gt 3).NAME | Should -Be @('a', 'b', 'c')
        ($pods | Where-Object AGE -lt (New-TimeSpan -Hours 1)).NAME | Should -Be @('b', 'c')
        ($pods | Where-Object READY -lt 1).NAME | Should -Be @('c')
        $pods[0].RESTARTS.ToString() | Should -BeExactly '10 (5m ago)'
    }

    It 'sums top pod cpu and memory, and sorts them by quantity' {
        $pods = @(k top pod)
        ($pods | Measure-Object 'CPU(cores)' -Sum).Sum | Should -Be 3
        ($pods | Measure-Object 'MEMORY(bytes)' -Sum).Sum | Should -Be (25 * 1MB)
        ($pods | Sort-Object 'MEMORY(bytes)' -Descending | Select-Object -First 1).NAME | Should -Be 'web-c7d75d445-xk9rw'
    }

    It 'types the node percent columns of top node' {
        $node = @(k top node)[0]
        ($node.'CPU(%)').Value | Should -Be 5
        ($node.'MEMORY(%)').Value | Should -Be 26
        $node.'MEMORY(bytes)'.Value | Should -Be 1GB
        $node.'MEMORY(bytes)'.ToString() | Should -BeExactly '1024Mi'
    }

    It 'reads the old kubectl top node header (CPU% / MEMORY%) as the same objects' {
        # top-node-legacy.txt is deliberately not in fixtures.json: it must not become a second view
        $legacy = [System.IO.File]::ReadAllText((Join-Path $script:FixtureDir 'top-node-legacy.txt'))
        Set-FakeKubectl -Arguments 'top', 'node' -Text $legacy
        $old = @(k top node)[0]
        Set-FakeKubectl -Arguments 'top', 'node' -Fixture 'top-node'
        $new = @(k top node)[0]

        ($old.PSObject.Properties.Name -join '|') | Should -Be 'NAME|CPU(cores)|CPU(%)|MEMORY(bytes)|MEMORY(%)'
        $old.PSObject.TypeNames[0] | Should -Be 'top-node'
        ($old.'CPU(%)').Value | Should -Be 5
        ($old.'MEMORY(%)').Value | Should -Be 26
        $old.'CPU(%)'.GetType().Name | Should -Be 'KubectlValue'
        $old.'MEMORY(%)'.GetType().Name | Should -Be 'KubectlValue'
        foreach ($name in $new.PSObject.Properties.Name) {
            "$($old.$name)" | Should -BeExactly "$($new.$name)"
        }
        $shown = $old | Format-Table | Out-String -Width 200
        $shown | Should -Match '5%'
        $shown | Should -Match '26%'
    }

    It 'sorts events by last seen as a duration' {
        $events = @(k get events)
        $sorted = @($events | Sort-Object 'LAST SEEN')
        $sorted[0].'LAST SEEN'.ToString() | Should -BeExactly '7s'
        $sorted[-1].'LAST SEEN'.ToString() | Should -BeExactly '6m52s'
    }

    It 'passes -o json straight through, with no typed objects' {
        Set-FakeKubectl -Arguments get, pod, -o, json -Text '{"items":[]}'
        $out = @(k get pod -o json)
        $out[0] | Should -BeOfType [string]
    }

    It 'gives k <Command> the type name <TypeName> (short names, -A, -o wide)' -ForEach @(
        @{ Command = 'get ingress'; Fixture = 'get-ingress'; Kargs = @('get', 'ingress'); TypeName = 'get-ingress' }
        @{ Command = 'get ing -A'; Fixture = 'get-ingress-ns'; Kargs = @('get', 'ing', '-A'); TypeName = 'get-ingress-ns' }
        @{ Command = 'get cm'; Fixture = 'get-configmap'; Kargs = @('get', 'cm'); TypeName = 'get-configmap' }
        @{ Command = 'get configmaps -A -o wide'; Fixture = 'get-configmap-ns-wide'; Kargs = @('get', 'configmaps', '-A', '-o', 'wide'); TypeName = 'get-configmap-ns-wide' }
        @{ Command = 'get secrets'; Fixture = 'get-secret'; Kargs = @('get', 'secrets'); TypeName = 'get-secret' }
        @{ Command = 'get secret -o wide'; Fixture = 'get-secret-wide'; Kargs = @('get', 'secret', '-o', 'wide'); TypeName = 'get-secret-wide' }
        @{ Command = 'get pvc'; Fixture = 'get-persistentvolumeclaim'; Kargs = @('get', 'pvc'); TypeName = 'get-persistentvolumeclaim' }
        @{ Command = 'get persistentvolumeclaims -A'; Fixture = 'get-persistentvolumeclaim-ns'; Kargs = @('get', 'persistentvolumeclaims', '-A'); TypeName = 'get-persistentvolumeclaim-ns' }
        @{ Command = 'get jobs'; Fixture = 'get-job'; Kargs = @('get', 'jobs'); TypeName = 'get-job' }
        @{ Command = 'get job -A -o wide'; Fixture = 'get-job-ns-wide'; Kargs = @('get', 'job', '-A', '-o', 'wide'); TypeName = 'get-job-ns-wide' }
        @{ Command = 'get sts'; Fixture = 'get-statefulset'; Kargs = @('get', 'sts'); TypeName = 'get-statefulset' }
        @{ Command = 'get statefulset -o wide'; Fixture = 'get-statefulset-wide'; Kargs = @('get', 'statefulset', '-o', 'wide'); TypeName = 'get-statefulset-wide' }
    ) {
        # the fake answers only the exact arguments it is given, so serve this spelling the fixture of its canonical form
        Set-FakeKubectl -Arguments $Kargs -Fixture $Fixture
        $result = @(k @Kargs)
        $result.Count | Should -BeGreaterThan 0
        $result | ForEach-Object { $_.PSObject.TypeNames[0] | Should -Be $TypeName }
    }

    It 'sorts and filters jobs, statefulsets and config data by their typed columns' {
        Set-FakeKubectl -Arguments get, job -Text @'
NAME      STATUS    COMPLETIONS   DURATION   AGE
a         Running   0/2           34s        3d13h
b         Complete  1/1           5m12s      45s
c         Running   1/2           2h3m       120d
'@
        $jobs = @(k get job)
        ($jobs | Sort-Object DURATION).NAME | Should -Be @('a', 'b', 'c')
        ($jobs | Where-Object COMPLETIONS -lt 1).NAME | Should -Be @('a', 'c')
        ($jobs | Sort-Object AGE).NAME | Should -Be @('b', 'a', 'c')
        $maps = @(k get configmap -A)
        ($maps | Sort-Object DATA -Descending | Select-Object -First 1).NAME | Should -Be 'extension-apiserver-authentication'
        ($maps | Where-Object DATA -gt 2).Count | Should -Be 2
    }

    It 'a bound persistent volume claim capacity sorts by size' {
        Set-FakeKubectl -Arguments get, persistentvolumeclaim -Text @'
NAME   STATUS   VOLUME    CAPACITY   ACCESS MODES   STORAGECLASS   VOLUMEATTRIBUTESCLASS   AGE
big    Bound    pvc-1     10Gi       RWO            local-path     <unset>                 3d
mid    Bound    pvc-2     512Mi      RWO            local-path     <unset>                 3d
new    Pending                                      local-path     <unset>                 5s
'@
        $claims = @(k get persistentvolumeclaim)
        ($claims | Where-Object CAPACITY -gt 1GB).NAME | Should -Be @('big')
        $claims[2].CAPACITY | Should -BeExactly ''
        { $claims | Sort-Object CAPACITY } | Should -Not -Throw
    }
}
