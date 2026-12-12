//
//  ContainerLookup.m
//
//  containermanagerd answers path queries for identifiers the caller cannot
//  enumerate: the path string is metadata, the sandbox token is the secret.
//  This lets us skip walking /private/var/mobile/Containers, which needs a
//  grant for the root that the query service will not issue.
//

#import "ContainerLookup.h"
#include <dlfcn.h>
#include <xpc/xpc.h>
#include <stdlib.h>

typedef void *(*cq_create_fn)(void);
typedef void (*cq_set_class_fn)(void *, uint64_t);
typedef void (*cq_set_identifiers_fn)(void *, xpc_object_t);
typedef void (*cq_set_part_fn)(void *, uint64_t);
typedef void *(*cq_get_single_fn)(void *);
typedef void (*cq_free_fn)(void *);
typedef char *(*cq_copy_path_fn)(void *);

static NSString *gLastDiagnostic = @"未查询";

NSString *cl_lastDiagnostic(void) {
    return gLastDiagnostic ?: @"未查询";
}

NSString *cl_pathForIdentifier(NSString *identifier) {
    if (identifier.length == 0) {
        gLastDiagnostic = @"identifier 为空";
        return nil;
    }
    void *mgr = dlopen("/usr/lib/system/libsystem_containermanager.dylib", RTLD_NOW | RTLD_LOCAL);
    if (!mgr) {
        gLastDiagnostic = @"无法加载 containermanager";
        return nil;
    }
    cq_create_fn queryCreate = (cq_create_fn)dlsym(mgr, "container_query_create");
    cq_set_class_fn setClass = (cq_set_class_fn)dlsym(mgr, "container_query_set_class");
    cq_set_identifiers_fn setIdentifiers = (cq_set_identifiers_fn)dlsym(mgr, "container_query_set_identifiers");
    cq_set_part_fn setPart = (cq_set_part_fn)dlsym(mgr, "container_query_operation_set_part");
    cq_get_single_fn getSingle = (cq_get_single_fn)dlsym(mgr, "container_query_get_single_result");
    cq_free_fn queryFree = (cq_free_fn)dlsym(mgr, "container_query_free");
    cq_copy_path_fn copyPath = (cq_copy_path_fn)dlsym(mgr, "container_copy_path");

    if (!queryCreate || !setClass || !setIdentifiers || !getSingle || !queryFree || !copyPath) {
        gLastDiagnostic = @"查询接口符号缺失";
        dlclose(mgr);
        return nil;
    }

    // Class 7 is the one Erosion uses for groups; the others cover app data
    // containers and system groups across iOS generations.
    uint64_t classes[] = {7, 8, 2, 3, 4, 5, 6};
    uint64_t parts[] = {3, 0, 1};
    NSString *found = nil;
    int attempts = 0;

    xpc_object_t idString = xpc_string_create(identifier.UTF8String);
    xpc_object_t idArray = xpc_array_create(NULL, 0);
    xpc_array_append_value(idArray, xpc_string_create(identifier.UTF8String));

    for (int c = 0; c < 7 && !found; c++) {
        for (int p = 0; p < 3 && !found; p++) {
            for (int mode = 0; mode < 2 && !found; mode++) {
            void *query = queryCreate();
            if (!query) { continue; }
            attempts++;
            setClass(query, classes[c]);
            setIdentifiers(query, mode == 0 ? idString : idArray);
            if (setPart) { setPart(query, parts[p]); }
            // No operation flags: a non-zero value filters the query and made
            // every lookup for another app's container come back empty.
            void *result = getSingle(query);
            if (result) {
                char *path = copyPath(result);
                if (path) {
                    NSString *value = [NSString stringWithUTF8String:path];
                    if (value.length) { found = value; }
                    free(path);
                }
            }
            queryFree(query);
            }
        }
    }

    dlclose(mgr);
    if (found) {
        gLastDiagnostic = [NSString stringWithFormat:@"%@ -> %@", identifier, found];
    } else {
        gLastDiagnostic = [NSString stringWithFormat:@"%@ 查询无结果（%d 次）", identifier, attempts];
    }
    return found;
}
