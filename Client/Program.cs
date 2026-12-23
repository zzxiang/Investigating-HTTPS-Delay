using System.Diagnostics;
using System.Globalization;

var timeoutSeconds = args.Length > 0 &&
                     double.TryParse(args[0], NumberStyles.Float, CultureInfo.InvariantCulture, out var parsedTimeoutSeconds) &&
                     parsedTimeoutSeconds > 0
    ? parsedTimeoutSeconds
    : 20d;

using var handler = new HttpClientHandler
{
    ServerCertificateCustomValidationCallback = (request, _, _, sslErrors) => true,
};

using var client = new HttpClient(handler)
{
    Timeout = TimeSpan.FromSeconds(timeoutSeconds),
};
var stopwatch = Stopwatch.StartNew();
Console.WriteLine($"Client sending request at {DateTimeOffset.Now:O}");

try
{
    using var response = await client.GetAsync("https://localhost:8443/");
    Console.WriteLine($"Client received response at {DateTimeOffset.Now:O}");
    response.EnsureSuccessStatusCode();

    Console.WriteLine(await response.Content.ReadAsStringAsync());
}
catch (Exception exception)
{
    Console.WriteLine($"Client received exception at {DateTimeOffset.Now:O}: {exception.GetType().Name}: {exception.Message}");
}
finally
{
    stopwatch.Stop();
    Console.WriteLine($"Client timeout: {timeoutSeconds:F2} s; elapsed time: {stopwatch.Elapsed.TotalMilliseconds:F2} ms");
}
