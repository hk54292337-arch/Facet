//
//  ContainerLookup.h
//
//  Resolves the on-disk path of any container (app data, App Group, system
//  group) through containermanagerd's query API. Ask for the path only; the
//  sandbox extension still comes from worse_query.
//

#ifndef ContainerLookup_h
#define ContainerLookup_h

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// Path of the container that owns `identifier`, e.g. com.apple.PosterBoard,
/// group.com.example.app or systemgroup.com.apple.configurationprofiles.
/// Returns nil when containermanagerd will not describe it.
NSString *_Nullable cl_pathForIdentifier(NSString *identifier);

/// Human readable summary of the last lookup, for on-screen diagnostics.
NSString *cl_lastDiagnostic(void);

NS_ASSUME_NONNULL_END

#endif /* ContainerLookup_h */
