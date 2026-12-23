param(
    [ValidateRange(0.001, 2147483647)]
    [double] $TimeoutSeconds = 20
)

$timeoutArgument = $TimeoutSeconds.ToString([System.Globalization.CultureInfo]::InvariantCulture)
dotnet run --project .\Client48\Client48.csproj -- $timeoutArgument