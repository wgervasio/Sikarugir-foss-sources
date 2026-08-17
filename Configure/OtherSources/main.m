#import <Cocoa/Cocoa.h>
#include <string.h>
#include <sys/sysctl.h>

static BOOL IsProcessTranslated(void)
{
    int translated = 0;
    size_t size = sizeof(translated);
    return sysctlbyname("sysctl.proc_translated", &translated, &size, NULL, 0) == 0 && translated == 1;
}

static int RunArchitectureSmokeTest(void)
{
    @autoreleasepool
    {
        NSBundle *bundle = [NSBundle mainBundle];
        NSArray<NSString *> *requiredResources = @[
            @"Defaults.plist",
            @"Configure.icns",
            @"cabextract",
            @"fntoggle",
            @"CustomEXE.app/Contents/MacOS/CustomEXE"
        ];

        if (![NSApplication sharedApplication] || ![bundle pathForResource:@"MainMenu" ofType:@"nib"])
            return 1;

        for (NSString *resource in requiredResources)
        {
            NSString *path = [bundle.resourcePath stringByAppendingPathComponent:resource];
            if (![[NSFileManager defaultManager] fileExistsAtPath:path])
                return 2;
        }

#if defined(__arm64__)
        const char *architecture = "arm64";
#elif defined(__x86_64__)
        const char *architecture = "x86_64";
#else
#error Unsupported macOS architecture
#endif

        printf("architecture=%s translated=%s\n", architecture, IsProcessTranslated() ? "yes" : "no");
        return 0;
    }
}

int main(int argc, char *argv[])
{
    if (argc == 2 && strcmp(argv[1], "--architecture-smoke-test") == 0)
        return RunArchitectureSmokeTest();

    return NSApplicationMain(argc,  (const char **) argv);
}
