$ErrorActionPreference = "Stop"
$root = Split-Path -Parent $MyInvocation.MyCommand.Path
$listener = [System.Net.Sockets.TcpListener]::new([System.Net.IPAddress]::Parse("127.0.0.1"), 8000)

Add-Type -AssemblyName System.Net.Http
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
$httpClient = [System.Net.Http.HttpClient]::new()
$httpClient.Timeout = [TimeSpan]::FromSeconds(150)

function Get-MimeType([string]$path) {
    switch ([IO.Path]::GetExtension($path).ToLowerInvariant()) {
        ".html" { "text/html; charset=utf-8" }
        ".js" { "text/javascript; charset=utf-8" }
        ".css" { "text/css; charset=utf-8" }
        ".json" { "application/json; charset=utf-8" }
        ".webmanifest" { "application/manifest+json" }
        ".png" { "image/png" }
        ".webp" { "image/webp" }
        ".jpg" { "image/jpeg" }
        ".jpeg" { "image/jpeg" }
        ".svg" { "image/svg+xml" }
        ".woff" { "font/woff" }
        ".woff2" { "font/woff2" }
        ".ico" { "image/x-icon" }
        default { "application/octet-stream" }
    }
}

function Send-HttpResponse(
    [System.Net.Sockets.NetworkStream]$stream,
    [int]$statusCode,
    [string]$reasonPhrase,
    [string]$contentType,
    [byte[]]$body
) {
    if ($null -eq $body) { $body = [byte[]]@() }
    $reasonPhrase = ($reasonPhrase -replace "[\r\n]", " ").Trim()
    $contentType = ($contentType -replace "[\r\n]", " ").Trim()
    if (-not $reasonPhrase) { $reasonPhrase = "OK" }
    if (-not $contentType) { $contentType = "application/octet-stream" }
    $head = "HTTP/1.1 $statusCode $reasonPhrase`r`nContent-Type: $contentType`r`nContent-Length: $($body.LongLength)`r`nCache-Control: no-cache`r`nConnection: close`r`n`r`n"
    $headBytes = [Text.Encoding]::ASCII.GetBytes($head)
    $stream.Write($headBytes, 0, $headBytes.Length)
    if ($body.Length -gt 0) { $stream.Write($body, 0, $body.Length) }
    $stream.Flush()
}

function Send-JsonError(
    [System.Net.Sockets.NetworkStream]$stream,
    [int]$statusCode,
    [string]$message
) {
    $payload = @{ success = $false; code = $statusCode; msg = $message } | ConvertTo-Json -Compress
    $bytes = [Text.Encoding]::UTF8.GetBytes($payload)
    Send-HttpResponse -stream $stream -statusCode $statusCode -reasonPhrase "Proxy Error" -contentType "application/json; charset=utf-8" -body $bytes
}

function Invoke-KieUploadProxy(
    [System.Net.Sockets.NetworkStream]$stream,
    [hashtable]$headers,
    [byte[]]$requestBody
) {
    $authorization = [string]$headers["authorization"]
    $apiKey = ""
    if ($authorization -match "^Bearer\s+(.+)$") {
        $apiKey = $Matches[1].Trim()
    } elseif ($authorization.Trim()) {
        $apiKey = $authorization.Trim()
    } elseif ($headers["x-api-key"]) {
        $apiKey = [string]$headers["x-api-key"]
    } elseif ($headers["api-key"]) {
        $apiKey = [string]$headers["api-key"]
    }

    if (-not $apiKey) {
        Send-JsonError -stream $stream -statusCode 401 -message "API Key Kie.ai tidak ditemukan. Periksa Pengaturan SONGNMFY."
        return
    }
    if ($requestBody.Length -lt 2) {
        Send-JsonError -stream $stream -statusCode 400 -message "Data unggah audio kosong."
        return
    }

    $upstreamRequest = $null
    $upstreamResponse = $null
    try {
        $upstreamRequest = [System.Net.Http.HttpRequestMessage]::new(
            [System.Net.Http.HttpMethod]::Post,
            "https://kieai.redpandaai.co/api/file-base64-upload"
        )
        $upstreamRequest.Headers.Authorization = [System.Net.Http.Headers.AuthenticationHeaderValue]::new("Bearer", $apiKey)
        [void]$upstreamRequest.Headers.TryAddWithoutValidation("x-api-key", $apiKey)
        [void]$upstreamRequest.Headers.TryAddWithoutValidation("api-key", $apiKey)
        $upstreamRequest.Content = [System.Net.Http.ByteArrayContent]::new($requestBody)
        $upstreamRequest.Content.Headers.ContentType = [System.Net.Http.Headers.MediaTypeHeaderValue]::Parse("application/json")

        $upstreamResponse = $httpClient.SendAsync($upstreamRequest).GetAwaiter().GetResult()
        $responseBytes = $upstreamResponse.Content.ReadAsByteArrayAsync().GetAwaiter().GetResult()
        $responseType = "application/json; charset=utf-8"
        if ($upstreamResponse.Content.Headers.ContentType) {
            $responseType = $upstreamResponse.Content.Headers.ContentType.ToString()
        }
        Send-HttpResponse -stream $stream -statusCode ([int]$upstreamResponse.StatusCode) -reasonPhrase $upstreamResponse.ReasonPhrase -contentType $responseType -body $responseBytes
        Write-Host "Kie audio upload: HTTP $([int]$upstreamResponse.StatusCode)"
    } catch {
        $safeMessage = "Proxy unggah Kie.ai gagal: $($_.Exception.GetBaseException().Message)"
        Send-JsonError -stream $stream -statusCode 502 -message $safeMessage
        Write-Host "Kie audio upload gagal: $($_.Exception.GetBaseException().Message)"
    } finally {
        if ($upstreamResponse) { $upstreamResponse.Dispose() }
        if ($upstreamRequest) { $upstreamRequest.Dispose() }
    }
}

function Invoke-SunoApiUploadProxy(
    [System.Net.Sockets.NetworkStream]$stream,
    [hashtable]$headers,
    [byte[]]$requestBody
) {
    $authorization = [string]$headers["authorization"]
    $apiKey = ""
    if ($authorization -match "^Bearer\s+(.+)$") {
        $apiKey = $Matches[1].Trim()
    } elseif ($authorization.Trim()) {
        $apiKey = $authorization.Trim()
    } elseif ($headers["x-api-key"]) {
        $apiKey = [string]$headers["x-api-key"]
    } elseif ($headers["api-key"]) {
        $apiKey = [string]$headers["api-key"]
    }

    if (-not $apiKey) {
        Send-JsonError -stream $stream -statusCode 401 -message "API Key SunoAPI.org tidak ditemukan. Periksa Pengaturan SONGNMFY."
        return
    }
    if ($requestBody.Length -lt 2) {
        Send-JsonError -stream $stream -statusCode 400 -message "Data unggah audio kosong."
        return
    }

    $upstreamRequest = $null
    $upstreamResponse = $null
    try {
        $upstreamRequest = [System.Net.Http.HttpRequestMessage]::new(
            [System.Net.Http.HttpMethod]::Post,
            "https://sunoapiorg.redpandaai.co/api/file-base64-upload"
        )
        $upstreamRequest.Headers.Authorization = [System.Net.Http.Headers.AuthenticationHeaderValue]::new("Bearer", $apiKey)
        [void]$upstreamRequest.Headers.TryAddWithoutValidation("x-api-key", $apiKey)
        [void]$upstreamRequest.Headers.TryAddWithoutValidation("api-key", $apiKey)
        $upstreamRequest.Content = [System.Net.Http.ByteArrayContent]::new($requestBody)
        $upstreamRequest.Content.Headers.ContentType = [System.Net.Http.Headers.MediaTypeHeaderValue]::Parse("application/json")

        $upstreamResponse = $httpClient.SendAsync($upstreamRequest).GetAwaiter().GetResult()
        $responseBytes = $upstreamResponse.Content.ReadAsByteArrayAsync().GetAwaiter().GetResult()
        $responseType = "application/json; charset=utf-8"
        if ($upstreamResponse.Content.Headers.ContentType) {
            $responseType = $upstreamResponse.Content.Headers.ContentType.ToString()
        }
        Send-HttpResponse -stream $stream -statusCode ([int]$upstreamResponse.StatusCode) -reasonPhrase $upstreamResponse.ReasonPhrase -contentType $responseType -body $responseBytes
        Write-Host "SunoAPI.org audio upload: HTTP $([int]$upstreamResponse.StatusCode)"
    } catch {
        $safeMessage = "Proxy unggah SunoAPI.org gagal: $($_.Exception.GetBaseException().Message)"
        Send-JsonError -stream $stream -statusCode 502 -message $safeMessage
        Write-Host "SunoAPI.org audio upload gagal: $($_.Exception.GetBaseException().Message)"
    } finally {
        if ($upstreamResponse) { $upstreamResponse.Dispose() }
        if ($upstreamRequest) { $upstreamRequest.Dispose() }
    }
}

$listener.Start()
Write-Host ""
Write-Host "SONGNMFY siap dibuka di http://127.0.0.1:8000/songnmfy/"
Write-Host "Proxy unggah audio Kie.ai dan SunoAPI.org lokal: AKTIF"
Write-Host "Biarkan jendela ini tetap terbuka. Tekan Ctrl+C untuk berhenti."
Write-Host ""

try {
    while ($true) {
        $client = $listener.AcceptTcpClient()
        try {
            $stream = $client.GetStream()
            $stream.ReadTimeout = 120000

            # Read the HTTP header byte-by-byte so StreamReader cannot buffer upload-body bytes.
            $headerBytes = New-Object 'System.Collections.Generic.List[byte]'
            $matched = 0
            while ($matched -lt 4) {
                $nextByte = $stream.ReadByte()
                if ($nextByte -lt 0) { break }
                $headerBytes.Add([byte]$nextByte)
                if ($headerBytes.Count -gt 65536) { throw "Header HTTP terlalu besar." }
                if ($nextByte -eq 13) {
                    if ($matched -eq 2) { $matched = 3 } else { $matched = 1 }
                } elseif ($nextByte -eq 10) {
                    if ($matched -eq 1) { $matched = 2 }
                    elseif ($matched -eq 3) { $matched = 4 }
                    else { $matched = 0 }
                } else {
                    $matched = 0
                }
            }
            if ($matched -ne 4) { throw "Header HTTP tidak lengkap." }

            $headerText = [Text.Encoding]::ASCII.GetString($headerBytes.ToArray())
            $headerText = $headerText.Substring(0, $headerText.Length - 4)
            $lines = $headerText -split "`r`n"
            $requestParts = $lines[0].Split(" ")
            if ($requestParts.Length -lt 2) { throw "Baris permintaan HTTP tidak valid." }
            $method = $requestParts[0].ToUpperInvariant()
            $urlPath = [Uri]::UnescapeDataString(($requestParts[1] -split "\?")[0])

            $headers = @{}
            for ($i = 1; $i -lt $lines.Length; $i++) {
                $separator = $lines[$i].IndexOf(":")
                if ($separator -gt 0) {
                    $key = $lines[$i].Substring(0, $separator).Trim().ToLowerInvariant()
                    $value = $lines[$i].Substring($separator + 1).Trim()
                    $headers[$key] = $value
                }
            }

            $bodyLength = [int64]0
            if ($headers.ContainsKey("content-length")) {
                $bodyLength = [int64]$headers["content-length"]
            } elseif ($headers["transfer-encoding"] -match "chunked") {
                Send-JsonError -stream $stream -statusCode 411 -message "Permintaan unggah harus menggunakan Content-Length."
                continue
            }
            if ($bodyLength -lt 0 -or $bodyLength -gt 25MB) {
                Send-JsonError -stream $stream -statusCode 413 -message "Data unggah terlalu besar."
                continue
            }

            $bodyMemory = New-Object System.IO.MemoryStream
            $buffer = New-Object byte[] 8192
            while ($bodyMemory.Length -lt $bodyLength) {
                $remaining = [int][Math]::Min($buffer.Length, $bodyLength - $bodyMemory.Length)
                $read = $stream.Read($buffer, 0, $remaining)
                if ($read -le 0) { break }
                $bodyMemory.Write($buffer, 0, $read)
            }
            if ($bodyMemory.Length -ne $bodyLength) {
                $bodyMemory.Dispose()
                throw "Body permintaan terpotong sebelum selesai diterima."
            }
            $requestBody = $bodyMemory.ToArray()
            $bodyMemory.Dispose()

            # The app uses this same-origin route to avoid browser CORS restrictions.
            if (($urlPath -eq "/kie-upload/api/file-base64-upload" -or
                 $urlPath -eq "/songnmfy/kie-upload/api/file-base64-upload" -or
                 $urlPath -eq "/SONGNMFY/kie-upload/api/file-base64-upload") -and $method -eq "POST") {
                Invoke-KieUploadProxy -stream $stream -headers $headers -requestBody $requestBody
                continue
            }

            if (($urlPath -eq "/sunoapi-upload/api/file-base64-upload" -or
                 $urlPath -eq "/songnmfy/sunoapi-upload/api/file-base64-upload" -or
                 $urlPath -eq "/SONGNMFY/sunoapi-upload/api/file-base64-upload") -and $method -eq "POST") {
                Invoke-SunoApiUploadProxy -stream $stream -headers $headers -requestBody $requestBody
                continue
            }

            if ($method -ne "GET" -and $method -ne "HEAD") {
                $message = [Text.Encoding]::UTF8.GetBytes("405 Method Not Allowed")
                Send-HttpResponse -stream $stream -statusCode 405 -reasonPhrase "Method Not Allowed" -contentType "text/plain; charset=utf-8" -body $message
                continue
            }

            if ($urlPath -eq "/") { $urlPath = "/songnmfy/" }
            if ($urlPath -eq "/songnmfy") { $urlPath = "/songnmfy/" }

            $relative = $urlPath.TrimStart("/") -replace "/", [IO.Path]::DirectorySeparatorChar
            $filePath = [IO.Path]::GetFullPath((Join-Path $root $relative))
            $basePath = [IO.Path]::GetFullPath($root).TrimEnd([IO.Path]::DirectorySeparatorChar) + [IO.Path]::DirectorySeparatorChar
            if (-not $filePath.StartsWith($basePath, [StringComparison]::OrdinalIgnoreCase)) {
                $statusCode = 403; $reason = "Forbidden"; $body = [Text.Encoding]::UTF8.GetBytes("403 Forbidden")
                $mime = "text/plain; charset=utf-8"
            } else {
                if (Test-Path -LiteralPath $filePath -PathType Container) {
                    $filePath = Join-Path $filePath "index.html"
                }
                if (Test-Path -LiteralPath $filePath -PathType Leaf) {
                    $statusCode = 200; $reason = "OK"; $body = [IO.File]::ReadAllBytes($filePath)
                    $mime = Get-MimeType $filePath
                } else {
                    $statusCode = 404; $reason = "Not Found"; $body = [Text.Encoding]::UTF8.GetBytes("404 - File tidak ditemukan: $urlPath")
                    $mime = "text/plain; charset=utf-8"
                }
            }
            if ($method -eq "HEAD") { $body = [byte[]]@() }
            Send-HttpResponse -stream $stream -statusCode $statusCode -reasonPhrase $reason -contentType $mime -body $body
        } catch {
            Write-Host "Permintaan gagal: $($_.Exception.GetBaseException().Message)"
            try {
                $message = [Text.Encoding]::UTF8.GetBytes("500 Internal Server Error")
                Send-HttpResponse -stream $stream -statusCode 500 -reasonPhrase "Internal Server Error" -contentType "text/plain; charset=utf-8" -body $message
            } catch {}
        } finally {
            $client.Close()
        }
    }
} finally {
    $listener.Stop()
    $httpClient.Dispose()
}
