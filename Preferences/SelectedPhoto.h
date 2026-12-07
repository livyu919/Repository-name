#import <UIKit/UIKit.h>
#import <sqlite3.h>

static NSArray *AOWChildren(NSString *path) {
    return [[NSFileManager defaultManager] contentsOfDirectoryAtPath:path error:nil];
}

static NSString *AOWSelectedPhotoPath(void) {
    NSString *containers = @"/var/mobile/Containers/Data/Application";
    NSString *store = nil;
    for (NSString *name in AOWChildren(containers)) {
        NSString *candidate = [[containers stringByAppendingPathComponent:name] stringByAppendingPathComponent:@"Library/Application Support/PRBPosterExtensionDataStore/61"];
        if ([[NSFileManager defaultManager] fileExistsAtPath:candidate]) {
            if (store) return nil;
            store = candidate;
        }
    }
    if (!store) return nil;
    NSString *database = [store stringByAppendingPathComponent:@"PBFPosterExtensionDataStoreSQLiteDatabase.sqlite3"];
    sqlite3 *db = NULL;
    sqlite3_stmt *stmt = NULL;
    NSString *uuid = nil;
    const char *query = "SELECT posterUUID FROM posterAttributes WHERE roleId='PRPosterRoleLockScreen' AND attributeIdentifier='SELECTED' AND attributePayload='1'";
    if (sqlite3_open_v2(database.fileSystemRepresentation, &db, SQLITE_OPEN_READONLY, NULL) == SQLITE_OK && sqlite3_prepare_v2(db, query, -1, &stmt, NULL) == SQLITE_OK && sqlite3_step(stmt) == SQLITE_ROW) {
        const char *text = (const char *)sqlite3_column_text(stmt, 0);
        if (text) uuid = [[NSUUID alloc] initWithUUIDString:[NSString stringWithUTF8String:text]].UUIDString;
        if (sqlite3_step(stmt) != SQLITE_DONE) uuid = nil;
    }
    sqlite3_finalize(stmt);
    sqlite3_close(db);
    if (!uuid) return nil;
    NSString *versions = [store stringByAppendingPathComponent:[NSString stringWithFormat:@"Extensions/com.apple.PhotosUIPrivate.PhotosPosterProvider/configurations/%@/versions", uuid]];
    NSArray *entries = AOWChildren(versions);
    if (entries.count != 1) return nil;
    NSString *version = [versions stringByAppendingPathComponent:entries.firstObject];
    NSString *configPath = [version stringByAppendingPathComponent:@"supplements/0/com.apple.posterkit.provider.supplementURL.homescreenConfiguration.plist"];
    NSDictionary *archive = [NSDictionary dictionaryWithContentsOfFile:configPath];
    NSArray *objects = archive[@"$objects"];
    if (![objects isKindOfClass:NSArray.class] || objects.count < 2) return nil;
    NSDictionary *config = objects[1];
    if (![config isKindOfClass:NSDictionary.class] || ![config[@"selectedAppearanceType"] isEqual:@0]) return nil;
    NSString *contents = [version stringByAppendingPathComponent:@"contents"];
    NSString *result = nil;
    for (NSString *asset in AOWChildren(contents)) {
        if (![[NSUUID alloc] initWithUUIDString:asset]) continue;
        if (result) return nil;
        NSString *resource = [[contents stringByAppendingPathComponent:asset] stringByAppendingPathComponent:@"input.segmentation/asset.resource"];
        for (NSString *name in AOWChildren(resource)) {
            if (![[name.stringByDeletingPathExtension lowercaseString] isEqual:@"original"]) continue;
            if (result) return nil;
            result = [resource stringByAppendingPathComponent:name];
        }
        if (!result) return nil;
    }
    return result;
}
