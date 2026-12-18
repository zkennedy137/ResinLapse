#import "TLConnectViewController.h"
#import "TLModel.h"

@interface TLConnectViewController () <UITextFieldDelegate>
@property (nonatomic, strong) UITextField *field;
@property (nonatomic, strong) UIButton *button;
@property (nonatomic, strong) UIActivityIndicatorView *spinner;
@property (nonatomic, strong) UILabel *errorLabel;
@end

@implementation TLConnectViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"ResinLapse";
    self.view.backgroundColor = UIColor.systemBackgroundColor;

    UILabel *heading = [self label:@"Connect to the computer running ResinLapse" font:[UIFont boldSystemFontOfSize:17] color:UIColor.labelColor];
    UILabel *sub = [self label:@"Enter its IP address or name. The port is 8080 unless you changed it."
                          font:[UIFont systemFontOfSize:14] color:UIColor.secondaryLabelColor];

    self.field = [[UITextField alloc] init];
    self.field.placeholder = @"192.168.1.20:8080";
    self.field.borderStyle = UITextBorderStyleRoundedRect;
    self.field.keyboardType = UIKeyboardTypeURL;
    self.field.autocapitalizationType = UITextAutocapitalizationTypeNone;
    self.field.autocorrectionType = UITextAutocorrectionTypeNo;
    self.field.returnKeyType = UIReturnKeyGo;
    self.field.clearButtonMode = UITextFieldViewModeWhileEditing;
    self.field.delegate = self;
    self.field.font = [UIFont systemFontOfSize:17];

    self.button = [UIButton buttonWithType:UIButtonTypeSystem];
    [self.button setTitle:@"Connect" forState:UIControlStateNormal];
    self.button.titleLabel.font = [UIFont boldSystemFontOfSize:17];
    self.button.backgroundColor = self.view.tintColor;
    [self.button setTitleColor:UIColor.whiteColor forState:UIControlStateNormal];
    self.button.layer.cornerRadius = 10;
    [self.button addTarget:self action:@selector(connect) forControlEvents:UIControlEventTouchUpInside];
    [self.button.heightAnchor constraintEqualToConstant:48].active = YES;

    self.spinner = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleMedium];
    self.spinner.hidesWhenStopped = YES;

    self.errorLabel = [self label:@"" font:[UIFont systemFontOfSize:14] color:UIColor.systemRedColor];

    UILabel *steps = [self label:@"On the computer: open ResinLapse → Settings, turn on “Enable web UI” and “Allow other devices on my network to connect”, and keep this iPhone on the same Wi-Fi."
                            font:[UIFont systemFontOfSize:13] color:UIColor.tertiaryLabelColor];

    NSString *version = [NSBundle.mainBundle objectForInfoDictionaryKey:@"CFBundleShortVersionString"] ?: @"?";
    UILabel *versionLabel = [self label:[NSString stringWithFormat:@"ResinLapse v%@", version]
                                   font:[UIFont systemFontOfSize:12] color:UIColor.tertiaryLabelColor];
    versionLabel.textAlignment = NSTextAlignmentCenter;

    UIStackView *stack = [[UIStackView alloc] initWithArrangedSubviews:@[heading, sub, self.field, self.button, self.spinner, self.errorLabel, steps, versionLabel]];
    stack.axis = UILayoutConstraintAxisVertical;
    stack.spacing = 14;
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    [stack setCustomSpacing:24 afterView:steps];
    [self.view addSubview:stack];

    UILayoutGuide *g = self.view.safeAreaLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [stack.leadingAnchor constraintEqualToAnchor:g.leadingAnchor constant:24],
        [stack.trailingAnchor constraintEqualToAnchor:g.trailingAnchor constant:-24],
        [stack.topAnchor constraintEqualToAnchor:g.topAnchor constant:32],
    ]];
}

- (UILabel *)label:(NSString *)text font:(UIFont *)font color:(UIColor *)color {
    UILabel *l = [UILabel new];
    l.text = text; l.font = font; l.textColor = color; l.numberOfLines = 0;
    return l;
}

- (BOOL)textFieldShouldReturn:(UITextField *)textField { [self connect]; return YES; }

- (void)connect {
    NSString *address = [self.field.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
    if (address.length == 0) return;
    [self.view endEditing:YES];
    self.errorLabel.text = @"";
    self.button.enabled = NO;
    [self.spinner startAnimating];
    [[TLModel shared] connectTo:address completion:^(NSString *error) {
        [self.spinner stopAnimating];
        self.button.enabled = YES;
        if (error) {
            self.errorLabel.text = error;
        } else if (self.onConnected) {
            self.onConnected();
        }
    }];
}

@end
