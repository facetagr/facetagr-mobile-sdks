#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface FaceTagrEngineBridge : NSObject

- (BOOL)initializeEngine;
- (NSString *)initializeEngineWithLicense:(NSString *)encryptedLicense;
- (NSString *)initializeEngineWithLicense:(NSString *)encryptedLicense
                             refreshToken:(NSString * _Nullable)refreshToken;
- (NSString *)saveModelFilesFromDirectory:(NSString *)sourceDirectoryPath;
- (NSString * _Nullable)devicePublicKey;
- (NSString *)saveModelFilesFromDirectory:(NSString *)sourceDirectoryPath
                                fileToken:(NSString * _Nullable)fileToken;
- (NSString *)saveDataToken:(NSString * _Nullable)dataToken;
- (NSString *)initializeEngineWithLicense:(NSString *)encryptedLicense
                            applicationId:(NSString *)applicationId
                                 platform:(NSString *)platform;
- (NSString *)initializeEngineWithLicense:(NSString *)encryptedLicense
                            applicationId:(NSString *)applicationId
                                 platform:(NSString *)platform
                            refreshToken:(NSString * _Nullable)refreshToken;
- (NSString *)checkLicense:(NSString *)encryptedLicense;
- (NSString *)checkLicense:(NSString *)encryptedLicense
             applicationId:(NSString *)applicationId
                  platform:(NSString *)platform;
- (NSString *)registerFaceFromImageData:(NSData *)imageData
                             externalId:(NSString *)externalId
                           externalName:(NSString *)externalName;
- (NSArray<NSDictionary *> *)detectFacesFromImageData:(NSData *)imageData;
- (NSString *)deleteRegisteredFace:(NSString *)externalId;
- (void)shutdownEngine;

@end

NS_ASSUME_NONNULL_END
