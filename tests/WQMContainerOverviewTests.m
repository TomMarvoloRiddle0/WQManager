#import <Foundation/Foundation.h>
#import "WQMContainerOverview.h"

static NSUInteger failures;
static void Check(BOOL ok, NSString *message) {
    if (!ok) { failures++; fprintf(stderr, "FAIL: %s\n", message.UTF8String); }
}
static WQMContainerObservation *Group(NSString *path, NSString *identifier, unsigned long long bytes) {
    return [WQMContainerObservation observationWithPath:path identifier:identifier
                                              sizeBytes:bytes sizeKnown:YES readable:YES
                                                 device:0 inode:0];
}
static WQMContainerOverview *Build(NSDictionary *apps, NSDictionary *extensions,
                                   NSArray *groups, NSArray *ownGroups, NSString *ownBundle,
                                   NSDictionary *records) {
    WQMContainerOverviewBuilder *builder = [WQMContainerOverviewBuilder new];
    builder.applicationContainers = apps ?: @{};
    builder.extensionContainers = extensions ?: @{};
    builder.sharedGroupContainers = groups ?: @[];
    builder.ownGroupIdentifiers = ownGroups ?: @[];
    builder.ownBundleIdentifier = ownBundle;
    builder.membershipRecords = records ?: @{};
    return [builder build];
}

int main(void) { @autoreleasepool {
    // Extension -> host app uses the longest installed host id and a dot boundary.
    {
        NSDictionary *apps = @{@"com.x.app": @"/private/var/mobile/Containers/Data/Application/A",
                               @"com.x.app.widget": @"/private/var/mobile/Containers/Data/Application/B"};
        NSDictionary *extensions = @{
            @"com.x.app.share": @"/private/var/mobile/Containers/Data/PluginKitPlugin/E1",
            @"com.x.app.widget.thing": @"/private/var/mobile/Containers/Data/PluginKitPlugin/E2",
            @"com.x.apple.thing": @"/private/var/mobile/Containers/Data/PluginKitPlugin/E3",
        };
        WQMContainerOverview *overview = Build(apps, extensions, nil, nil, nil, nil);
        NSArray *list = [overview entriesOfKind:WQMContainerKindExtension];
        Check(list.count == 3, @"every extension container is listed once");
        WQMContainerEntry *share = [overview entryForPath:@"/private/var/mobile/Containers/Data/PluginKitPlugin/E1"];
        Check([share.owners isEqualToArray:@[@"com.x.app"]], @"plain extension resolves to its host app");
        Check(share.ownership == WQMContainerOwnershipVerified
              && share.evidence == WQMContainerEvidenceBundleHierarchy,
              @"extension hosting is a verified association");
        WQMContainerEntry *nested = [overview entryForPath:@"/private/var/mobile/Containers/Data/PluginKitPlugin/E2"];
        Check([nested.owners isEqualToArray:@[@"com.x.app.widget"]],
              @"nested app id wins over its own parent prefix");
        WQMContainerEntry *apple = [overview entryForPath:@"/private/var/mobile/Containers/Data/PluginKitPlugin/E3"];
        Check(apple.ownership == WQMContainerOwnershipUnknown
              && apple.unknownReason == WQMContainerUnknownReasonHostAppMissing,
              @"a dotted id that is not nested stays unresolved");
    }

    // Own entitlement is the only app->group membership that can be verified.
    {
        WQMContainerObservation *own = Group(@"/private/var/mobile/Containers/Shared/AppGroup/G1",
                                             @"group.mumu.wqmanager", 4096);
        WQMContainerOverview *overview = Build(@{}, @{}, @[own], @[@"group.mumu.wqmanager"],
                                               @"mumu.pduola.WQManager", nil);
        WQMContainerEntry *entry = overview.entries.firstObject;
        Check(entry.ownership == WQMContainerOwnershipVerified && entry.ownBuild,
              @"own entitlement verifies its own shared group");
        Check(entry.evidence == WQMContainerEvidenceOwnEntitlement
              && [entry.owners isEqualToArray:@[@"mumu.pduola.WQManager"]],
              @"own group owner is this build");
        Check([overview knownBytesOfKind:WQMContainerKindSharedGroup] == 4096,
              @"a verified container contributes its bytes once");
    }

    // A group that no readable source claims stays unknown - never guessed.
    {
        WQMContainerObservation *group = Group(@"/private/var/mobile/Containers/Shared/AppGroup/G2",
                                               @"group.other.app", 2048);
        WQMContainerOverview *overview = Build(@{@"com.other.app": @"/data/other"}, @{}, @[group],
                                               @[@"group.mumu.wqmanager"], @"mumu.pduola.WQManager", nil);
        WQMContainerEntry *entry = overview.entries.firstObject;
        Check(entry.ownership == WQMContainerOwnershipUnknown, @"unknown groups are not attributed");
        Check(entry.unknownReason == WQMContainerUnknownReasonNoMembershipSource,
              @"the reason points at the missing membership source");
        Check(entry.owners.count == 0, @"no owner is invented");
        Check(entry.sizeKnown && entry.sizeBytes == 2048,
              @"unknown ownership still reports the bytes it measured");
    }

    // "group.<bundle id>" is a suspicion: recorded, never counted as ownership.
    {
        WQMContainerObservation *group = Group(@"/private/var/mobile/Containers/Shared/AppGroup/G3",
                                               @"group.com.other.app", 1024);
        WQMContainerOverview *overview = Build(@{@"com.other.app": @"/data/other"}, @{}, @[group], nil, nil, nil);
        WQMContainerEntry *entry = overview.entries.firstObject;
        Check(entry.ownership == WQMContainerOwnershipSuspected, @"name convention is only a suspicion");
        Check(entry.evidence == WQMContainerEvidenceNameConvention, @"evidence records the convention");
        Check([entry.owners isEqualToArray:@[@"com.other.app"]], @"the hinted id is visible in the UI");
        Check([overview countOfKind:WQMContainerKindSharedGroup
                         ownership:WQMContainerOwnershipVerified] == 0,
              @"a suspicion is not counted as verified");
    }

    // An authoritative record that names both sides upgrades the verdict.
    {
        NSArray *groups = @[Group(@"/private/var/mobile/Containers/Shared/AppGroup/G4", @"group.shared.team", 300),
                            Group(@"/private/var/mobile/Containers/Shared/AppGroup/G5", @"group.single.team", 500)];
        NSDictionary *records = @{@"group.shared.team": @[@"com.a.app", @"com.b.app"],
                                  @"group.single.team": @[@"com.a.app"]};
        WQMContainerOverview *overview = Build(@{}, @{}, groups, nil, nil, records);
        WQMContainerEntry *shared = [overview entryForPath:@"/private/var/mobile/Containers/Shared/AppGroup/G4"];
        Check(shared.ownership == WQMContainerOwnershipShared && shared.owners.count == 2,
              @"two recorded owners make a shared container");
        Check(shared.evidence == WQMContainerEvidenceMembershipRecord, @"membership record is the evidence");
        WQMContainerEntry *single = [overview entryForPath:@"/private/var/mobile/Containers/Shared/AppGroup/G5"];
        Check(single.ownership == WQMContainerOwnershipVerified, @"one recorded owner is verified");
    }

    // Duplicates collapse; different containers with the same id do not.
    {
        NSString *path = @"/private/var/mobile/Containers/Shared/AppGroup/G6";
        NSDictionary *apps = @{@"com.a.app": @"/data/a"};
        NSArray *groups = @[Group(path, @"group.com.a.app", 7000),
                            Group(path, @"group.com.a.app", 7000),
                            Group([path stringByAppendingString:@"/"], @"group.com.a.app", 7000)];
        WQMContainerOverview *overview = Build(apps, @{}, groups, nil, nil, nil);
        Check(overview.entries.count == 1, @"repeated observations of one path collapse");
        Check(overview.entries.firstObject.observationCount == 3, @"every observation is still counted");
        Check([overview knownBytesOfKind:WQMContainerKindSharedGroup] == 7000,
              @"collapsed duplicates are measured once");

        NSArray *two = @[Group(@"/g/one", @"group.dup", 100),
                         Group(@"/g/two", @"group.dup", 200)];
        WQMContainerOverview *split = Build(nil, nil, two, nil, nil, nil);
        Check(split.entries.count == 2, @"one id on two containers stays two containers");
        Check([split entriesWithDuplicateIdentifier].count == 2, @"both sides are flagged");
        Check(split.entries.firstObject.duplicateContainerCount == 2,
              @"the badge counts the containers, not this entry's own paths");
        Check([split knownBytesOfKind:WQMContainerKindSharedGroup] == 300,
              @"distinct containers are both measured");
    }

    // Same container through /var and /private/var, and through device+inode.
    {
        NSArray *groups = @[[WQMContainerObservation observationWithPath:@"/var/mobile/Containers/Shared/AppGroup/G7"
                                                             identifier:@"group.alias" sizeBytes:10 sizeKnown:YES
                                                               readable:YES device:0 inode:0],
                            [WQMContainerObservation observationWithPath:@"/private/var/mobile/Containers/Shared/AppGroup/G7"
                                                             identifier:@"group.alias" sizeBytes:10 sizeKnown:YES
                                                               readable:YES device:0 inode:0]];
        WQMContainerOverview *overview = Build(nil, nil, groups, nil, nil, nil);
        Check(overview.entries.count == 1, @"/var and /private/var describe one container");
        Check([overview knownBytesOfKind:WQMContainerKindSharedGroup] == 10, @"the alias is measured once");
    }
    {
        NSArray *groups = @[[WQMContainerObservation observationWithPath:@"/g/link1" identifier:@"group.inode"
                                                              sizeBytes:5 sizeKnown:YES readable:YES
                                                                 device:41 inode:77],
                            [WQMContainerObservation observationWithPath:@"/g/link2" identifier:@"group.inode"
                                                              sizeBytes:5 sizeKnown:YES readable:YES
                                                                 device:41 inode:77]];
        WQMContainerOverview *overview = Build(nil, nil, groups, nil, nil, nil);
        Check(overview.entries.count == 1, @"device+inode identifies the same container");
        Check(overview.entries.firstObject.pathCount == 2, @"both paths remain visible");
    }

    // Conflicts are surfaced, not merged into a plausible-looking answer.
    {
        NSArray *groups = @[Group(@"/g/conflict", @"group.one", 10),
                            Group(@"/g/conflict", @"group.two", 10)];
        WQMContainerOverview *overview = Build(nil, nil, groups, nil, nil, nil);
        Check(overview.entries.count == 1, @"one path is one container");
        WQMContainerEntry *entry = overview.entries.firstObject;
        Check(entry.identityConflict, @"two identifiers on one path are a conflict");
        Check(entry.ownership == WQMContainerOwnershipUnknown
              && entry.unknownReason == WQMContainerUnknownReasonIdentityConflict,
              @"a conflict is never resolved by picking one id");
        Check([overview entriesWithIdentityConflict].count == 1, @"the UI can list conflicts");
    }

    // Size and readability gaps are reported, not replaced with zeros presented as facts.
    {
        NSArray *groups = @[[WQMContainerObservation observationWithPath:@"/g/unknown-size"
                                                             identifier:@"group.u" sizeBytes:0 sizeKnown:NO
                                                               readable:YES device:0 inode:0],
                            [WQMContainerObservation observationWithPath:@"/g/unreadable"
                                                             identifier:@"group.r" sizeBytes:123 sizeKnown:YES
                                                               readable:NO device:0 inode:0]];
        WQMContainerOverview *overview = Build(nil, nil, groups, nil, nil, nil);
        Check(overview.unknownSizeCount == 1, @"unknown sizes are counted separately");
        Check(overview.unreadableCount == 1, @"unreadable containers are counted separately");
        Check([overview knownBytesOfKind:WQMContainerKindSharedGroup] == 123,
              @"an unknown size contributes nothing to the total");
    }

    // Invalid input never becomes an entry.
    {
        NSArray *groups = @[Group(@"relative/path", @"group.a", 10),
                            Group(@"/g/../escape", @"group.b", 10),
                            Group(@"/", @"", 10)];
        NSDictionary *apps = @{@"not-a-bundle-id": @"/data/x",
                               @"com.ok.app": @"also-relative"};
        WQMContainerOverview *overview = Build(apps, nil, groups, nil, nil, nil);
        Check(overview.entries.count == 0, @"no entry is created from an invalid path");
        Check(overview.invalidObservationCount == 5, @"invalid paths and bundle ids are counted, not ignored");
    }

    // Deterministic ordering: largest known container first, unknowns last.
    {
        NSArray *groups = @[[WQMContainerObservation observationWithPath:@"/g/small" identifier:@"group.small"
                                                              sizeBytes:10 sizeKnown:YES readable:YES device:0 inode:0],
                            [WQMContainerObservation observationWithPath:@"/g/big" identifier:@"group.big"
                                                              sizeBytes:900 sizeKnown:YES readable:YES device:0 inode:0],
                            [WQMContainerObservation observationWithPath:@"/g/none" identifier:@"group.none"
                                                              sizeBytes:0 sizeKnown:NO readable:YES device:0 inode:0]];
        WQMContainerOverview *overview = Build(nil, nil, groups, nil, nil, nil);
        NSArray *identifiers = [overview.entries valueForKey:@"identifier"];
        Check([identifiers isEqualToArray:(@[@"group.big", @"group.small", @"group.none"])],
              @"ordering is stable and puts unknown sizes last");
    }

    // Empty input stays empty instead of inventing a section.
    {
        WQMContainerOverview *overview = Build(nil, nil, nil, nil, nil, nil);
        Check(overview.entries.count == 0 && overview.invalidObservationCount == 0,
              @"an empty build is an empty overview");
        Check([overview knownBytesOfKind:WQMContainerKindSharedGroup] == 0, @"no bytes without containers");
        Check([overview entryForPath:@"/g/nothing"] == nil, @"missing paths resolve to nil");
    }

    // Members that are not bundle ids are ignored rather than shown as apps.
    {
        NSDictionary *records = @{@"group.sloppy": @[@"com.real.app", @"", @"   "]};
        NSArray *groups = @[Group(@"/g/sloppy", @"group.sloppy", 1)];
        WQMContainerOverview *overview = Build(nil, nil, groups, nil, nil, records);
        WQMContainerEntry *entry = overview.entries.firstObject;
        Check(entry.ownership == WQMContainerOwnershipVerified
              && [entry.owners isEqualToArray:@[@"com.real.app"]],
              @"blank members are filtered out of a membership record");
    }

    // A discovered extension is not "unreadable" until something opened it.
    {
        NSDictionary *apps = @{@"com.x.app": @"/private/var/mobile/Containers/Data/Application/A"};
        NSDictionary *extensions = @{@"com.x.app.share": @"/private/var/mobile/Containers/Data/PluginKitPlugin/E1",
                                     @"com.x.app.orphan": @"/private/var/mobile/Containers/Data/PluginKitPlugin/E2"};
        WQMContainerOverviewBuilder *builder = [WQMContainerOverviewBuilder new];
        builder.applicationContainers = apps;
        builder.extensionContainers = extensions;
        builder.extensionObservations = @[
            [WQMContainerObservation observationWithPath:@"/private/var/mobile/Containers/Data/PluginKitPlugin/E1"
                                             identifier:@"com.x.app.share" sizeBytes:4096 sizeKnown:YES
                                               readable:YES device:0 inode:0]];
        WQMContainerOverview *overview = [builder build];
        WQMContainerEntry *measured = [overview entryForPath:@"/private/var/mobile/Containers/Data/PluginKitPlugin/E1"];
        WQMContainerEntry *discovered = [overview entryForPath:@"/private/var/mobile/Containers/Data/PluginKitPlugin/E2"];
        Check(measured.probed && measured.readable && measured.sizeKnown && measured.sizeBytes == 4096,
              @"an extension observation supplies size and readability");
        Check(!discovered.probed && !discovered.readable,
              @"an extension without an observation is discovered, not declared unreadable");
        Check(overview.unreadableCount == 0 && overview.unknownSizeCount == 0,
              @"unprobed containers are excluded from the unreadable and unknown-size counts");
    }

    // A probed extension that cannot be read is counted as unreadable.
    {
        NSDictionary *extensions = @{@"com.y.app.share": @"/private/var/mobile/Containers/Data/PluginKitPlugin/E9"};
        WQMContainerOverviewBuilder *builder = [WQMContainerOverviewBuilder new];
        builder.extensionContainers = extensions;
        builder.extensionObservations = @[
            [WQMContainerObservation observationWithPath:@"/private/var/mobile/Containers/Data/PluginKitPlugin/E9"
                                             identifier:@"com.y.app.share" sizeBytes:0 sizeKnown:NO
                                               readable:NO device:0 inode:0]];
        WQMContainerOverview *overview = [builder build];
        Check(overview.entries.firstObject.probed && overview.unreadableCount == 1,
              @"a probed but unreadable extension is counted");
    }

    // Shared groups are probed when the collector opened them, and honest about
    // never having looked when it ran out of time on a large device.
    {
        WQMContainerOverview *overview = Build(nil, nil, @[Group(@"/g/one", @"group.one", 5)], nil, nil, nil);
        Check(overview.entries.firstObject.probed, @"a measured shared group reports probed");
    }
    {
        WQMContainerObservation *unopened =
            [WQMContainerObservation observationWithPath:@"/g/two" identifier:@"group.two"
                                               sizeBytes:0 sizeKnown:NO readable:NO
                                                  device:0 inode:0];
        WQMContainerOverview *overview = Build(nil, nil, @[unopened], nil, nil, nil);
        Check(overview.entries.count == 1 && !overview.entries.firstObject.probed,
              @"a shared group left unmeasured is not reported as probed");
        Check(overview.unreadableCount == 0 && overview.unknownSizeCount == 0,
              @"an unmeasured shared group is not counted as unreadable");
    }

    if (failures) { fprintf(stderr, "%lu container overview checks failed\n", (unsigned long)failures); return 1; }
    printf("WQM container overview tests passed\n");
    return 0;
}}
