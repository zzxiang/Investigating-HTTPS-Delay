using System;
using System.Diagnostics;
using System.Globalization;
using System.Net.Http;
using System.Threading.Tasks;

internal static class Program
{
    private static async Task Main(string[] args)
    {
        var timeoutSeconds = args.Length > 0 &&
                             double.TryParse(args[0], NumberStyles.Float, CultureInfo.InvariantCulture, out var parsedTimeoutSeconds) &&
                             parsedTimeoutSeconds > 0
            ? parsedTimeoutSeconds
            : 20d;

        using (var handler = new HttpClientHandler
        {
            ServerCertificateCustomValidationCallback = (request, certificate, chain, sslErrors) => true,
        })
        using (var client = new HttpClient(handler)
        {
            Timeout = TimeSpan.FromSeconds(timeoutSeconds),
        })
        {
            var stopwatch = Stopwatch.StartNew();
            Console.WriteLine("Client sending request at {0:O}", DateTimeOffset.Now);

            try
            {
                using (var response = await client.GetAsync("https://localhost:8443/"))
                {
                    Console.WriteLine("Client received response at {0:O}", DateTimeOffset.Now);
                    response.EnsureSuccessStatusCode();

                    Console.WriteLine(await response.Content.ReadAsStringAsync());
                }
            }
            catch (Exception exception)
            {
                Console.WriteLine(
                    "Client received exception at {0:O}: {1}: {2}",
                    DateTimeOffset.Now,
                    exception.GetType().Name,
                    exception.Message);
            }
            finally
            {
                stopwatch.Stop();
                Console.WriteLine(
                    "Client timeout: {0:F2} s; elapsed time: {1:F2} ms",
                    timeoutSeconds,
                    stopwatch.Elapsed.TotalMilliseconds);
            }
        }
    }
}
